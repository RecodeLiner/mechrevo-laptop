// SPDX-License-Identifier: GPL-2.0-only
// Jiaolong X6xR55xK: _Q88 notifies NPCF several times. Other EC queries
// notify it too, so compare the actual ACPI fields instead of cycling a key.
#include <linux/acpi.h>
#include <linux/delay.h>
#include <linux/dmi.h>
#include <linux/mutex.h>
#include <linux/platform_profile.h>
#include <linux/module.h>
#include <linux/platform_device.h>
#include <linux/version.h>
#include <linux/workqueue.h>

#if LINUX_VERSION_CODE < KERNEL_VERSION(6, 17, 0)
#define system_percpu_wq system_wq
#endif

#define EC_PATH "\\_SB_.PCI0.SBRG.EC0_"
#define NPCF_PATH "\\_SB_.NPCF"

static acpi_handle ec, npcf;
static struct platform_device *pdev;
static const char *profile;
static const char saver[] = "power-saver";
static const char normal[] = "balanced";
static const char turbo[] = "performance";

static const char *read_profile(void)
{
	unsigned long long tbme, ufme;

	if (ACPI_FAILURE(acpi_evaluate_integer(ec, "TBME", NULL, &tbme)) ||
	    ACPI_FAILURE(acpi_evaluate_integer(ec, "UFME", NULL, &ufme)))
		return NULL;

	if (tbme > 1 || ufme > 1 || (tbme && ufme))
		return NULL;

	return tbme ? turbo : ufme ? saver : normal;
}

/*
 * The BIOS exposes byte access through INOU.ECRR/ECRW. Limit writes to
 * the three physical button values for this board and BIOS. No raw sysfs
 * writer, fan curves, custom mode or Control Center ownership changes.
 */
#define MODE_OFFSET 0x751
#define OFFICE_BYTE 0xa0
#define NORMAL_BYTE 0x20
#define TURBO_BYTE  0x30

static acpi_handle inou;
static struct device *ppdev;
static DEFINE_MUTEX(mode_lock);
static bool read_only;
module_param(read_only, bool, 0444);
MODULE_PARM_DESC(read_only, "Only follow the physical mode button");

static int read_byte(void)
{
	union acpi_object arg = { .integer = { ACPI_TYPE_INTEGER, MODE_OFFSET } };
	struct acpi_object_list args = { 1, &arg };
	unsigned long long value;

	if (ACPI_FAILURE(acpi_evaluate_integer(inou, "ECRR", &args, &value)) ||
	    value > 0xff)
		return -EIO;
	return value;
}

static int checked_byte(void)
{
	unsigned long long custom;
	const char *actual;
	int value;

	if (ACPI_FAILURE(acpi_evaluate_integer(ec, "CUME", NULL, &custom)))
		return -EIO;
	if (custom)
		return -EBUSY;

	actual = read_profile();
	value = read_byte();
	if ((value == NORMAL_BYTE && actual == normal) ||
	    (value == OFFICE_BYTE && actual == saver) ||
	    (value == TURBO_BYTE && actual == turbo))
		return value;
	return -EIO;
}

static int mode_probe(void *data, unsigned long *choices)
{
	set_bit(PLATFORM_PROFILE_LOW_POWER, choices);
	set_bit(PLATFORM_PROFILE_BALANCED, choices);
	set_bit(PLATFORM_PROFILE_PERFORMANCE, choices);
	return 0;
}

static int mode_get(struct device *dev, enum platform_profile_option *option)
{
	const char *actual;

	guard(mutex)(&mode_lock);
	actual = read_profile();
	if (!actual)
		return -EIO;
	*option = actual == turbo ? PLATFORM_PROFILE_PERFORMANCE :
		  actual == saver ? PLATFORM_PROFILE_LOW_POWER :
				    PLATFORM_PROFILE_BALANCED;
	return 0;
}

static int mode_set(struct device *dev, enum platform_profile_option option)
{
	union acpi_object argv[2] = {
		{ .integer = { ACPI_TYPE_INTEGER, MODE_OFFSET } },
		{ .integer = { ACPI_TYPE_INTEGER, 0 } },
	};
	struct acpi_object_list args = { ARRAY_SIZE(argv), argv };
	const char *next;
	int target, old;

	switch (option) {
	case PLATFORM_PROFILE_LOW_POWER:
		next = saver;
		target = OFFICE_BYTE;
		break;
	case PLATFORM_PROFILE_BALANCED:
		next = normal;
		target = NORMAL_BYTE;
		break;
	case PLATFORM_PROFILE_PERFORMANCE:
		next = turbo;
		target = TURBO_BYTE;
		break;
	default:
		return -EOPNOTSUPP;
	}

	guard(mutex)(&mode_lock);
	old = checked_byte();
	if (old < 0)
		return old;
	if (old == target)
		return 0;

	argv[1].integer.value = target;
	if (ACPI_FAILURE(acpi_evaluate_object(inou, "ECRW", &args, NULL)))
		return -EIO;

	/* Verify once after settling. Never repeat or force a rejected write. */
	msleep(80);
	if (checked_byte() != target) {
		dev_warn_ratelimited(dev, "Firmware did not confirm %s\n", next);
		return -EIO;
	}
	WRITE_ONCE(profile, next);
	return 0;
}

static const struct platform_profile_ops mode_ops = {
	.probe = mode_probe,
	.profile_get = mode_get,
	.profile_set = mode_set,
};

static bool supported_firmware(void)
{
	return !read_only && dmi_match(DMI_BIOS_VERSION, "N.1.40MRO57") &&
	       ACPI_SUCCESS(acpi_get_handle(NULL, "\\_SB_.INOU", &inou)) &&
	       acpi_has_method(inou, "ECRR") && acpi_has_method(inou, "ECRW") &&
	       checked_byte() >= 0;
}

static bool native_control;
static ssize_t control_show(struct device *dev, struct device_attribute *attr,
			    char *buf)
{
	return sysfs_emit(buf, "%s\n", READ_ONCE(native_control) ?
			  "platform" : "button");
}
static DEVICE_ATTR_RO(control);

static ssize_t profile_show(struct device *dev, struct device_attribute *attr,
			    char *buf)
{
	return sysfs_emit(buf, "%s\n", READ_ONCE(profile));
}
static DEVICE_ATTR_RO(profile);

static struct attribute *mode_attrs[] = { &dev_attr_profile.attr, &dev_attr_control.attr, NULL };
ATTRIBUTE_GROUPS(mode);

static void refresh_profile(struct work_struct *work)
{
	char *env[] = { "MECHREVO_MODE_CHANGED=1", NULL };
	const char *next;

	scoped_guard(mutex, &mode_lock) {
		next = read_profile();
		if (!next) {
			dev_warn_ratelimited(&pdev->dev, "Unable to read ACPI power mode\n");
			return;
		}
		if (next == READ_ONCE(profile))
			return;
		WRITE_ONCE(profile, next);
	}
	dev_info(&pdev->dev, "Firmware profile: %s\n", next);
	/* The platform core takes its own lock before calling mode_get/set. */
	if (ppdev)
		platform_profile_notify(ppdev);
	else
		kobject_uevent_env(&pdev->dev.kobj, KOBJ_CHANGE, env);
}
static DECLARE_DELAYED_WORK(refresh, refresh_profile);

static void mode_notify(acpi_handle handle, u32 event, void *data)
{
	/* Coalesce a burst into one read after the firmware finishes switching. */
	if (event == 0xc0)
		mod_delayed_work(system_percpu_wq, &refresh, msecs_to_jiffies(80));
}

static int __init mode_init(void)
{
	int ret;

	if (!dmi_match(DMI_SYS_VENDOR, "MECHREVO") ||
	    !dmi_match(DMI_BOARD_NAME, "JIAOLONG Series-X6xR55xK"))
		return -ENODEV;

	if (ACPI_FAILURE(acpi_get_handle(NULL, EC_PATH, &ec)) ||
	    ACPI_FAILURE(acpi_get_handle(NULL, NPCF_PATH, &npcf)))
		return -ENODEV;

	profile = read_profile();
	if (!profile) {
		pr_err("mechrevo-mode-key: cannot read TBME/UFME\n");
		return -EIO;
	}

	native_control = supported_firmware();
	pdev = platform_device_alloc("mechrevo-mode-key", PLATFORM_DEVID_NONE);
	if (!pdev)
		return -ENOMEM;
	pdev->dev.groups = mode_groups;
	ret = platform_device_add(pdev);
	if (ret) {
		platform_device_put(pdev);
		return ret;
	}

	if (native_control) {
		ppdev = platform_profile_register(&pdev->dev, "mechrevo", NULL,
						  &mode_ops);
		if (IS_ERR(ppdev)) {
			dev_warn(&pdev->dev, "Platform profile unavailable: %ld\n",
				 PTR_ERR(ppdev));
			ppdev = NULL;
			WRITE_ONCE(native_control, false);
		}
	}
	if (ACPI_FAILURE(acpi_install_notify_handler(npcf, ACPI_DEVICE_NOTIFY,
						    mode_notify, NULL))) {
		dev_err(&pdev->dev, "Cannot subscribe to NPCF notifications\n");
		if (ppdev)
			platform_profile_remove(ppdev);
		platform_device_unregister(pdev);
		return -EIO;
	}
	dev_info(&pdev->dev, "Initial firmware profile: %s (%s)\n",
		 READ_ONCE(profile), ppdev ? "platform" : "button only");
	return 0;
}

static void __exit mode_exit(void)
{
	acpi_remove_notify_handler(npcf, ACPI_DEVICE_NOTIFY, mode_notify);
	cancel_delayed_work_sync(&refresh);
	if (ppdev)
		platform_profile_remove(ppdev);
	platform_device_unregister(pdev);
}

module_init(mode_init);
module_exit(mode_exit);
MODULE_LICENSE("GPL");
MODULE_DESCRIPTION("Mechrevo Jiaolong X6xR55xK ACPI platform profiles");

// SPDX-License-Identifier: GPL-2.0-only
/*
 * Minimal Oplus /proc/oplusVersion and /proc/oplusManifest symlinks
 * required by ColorOS /odm/etc/vintf/manifest/ fragments:
 *   manifest_telephony_nfc.xml -> //proc/oplusVersion/manifest
 *   network_manifest.xml       -> //proc/oplusManifest/network_manifest
 */

#include <linux/init.h>
#include <linux/module.h>
#include <linux/proc_fs.h>
#include <linux/seq_file.h>

static int oplus_prjname_show(struct seq_file *m, void *v)
{
	seq_puts(m, "21841\n");
	return 0;
}

static int __init oplus_vintf_proc_init(void)
{
	struct proc_dir_entry *ver_dir;
	struct proc_dir_entry *man_dir;

	ver_dir = proc_mkdir("oplusVersion", NULL);
	if (ver_dir) {
		proc_symlink("manifest", ver_dir, "/odm/etc/vintf/manifest_dsds.xml");
		proc_create_single("prjName", 0444, ver_dir, oplus_prjname_show);
	}

	man_dir = proc_mkdir("oplusManifest", NULL);
	if (man_dir) {
		proc_symlink("network_manifest", man_dir,
			     "/odm/etc/vintf/network_manifest_dsds.xml");
	}

	pr_info("oplus_vintf_proc: created /proc/oplusVersion/manifest and /proc/oplusManifest/network_manifest\n");
	return 0;
}
device_initcall(oplus_vintf_proc_init);

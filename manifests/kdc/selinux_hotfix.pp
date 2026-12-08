# **NOTE: THIS IS A [PRIVATE](https://github.com/puppetlabs/puppetlabs-stdlib#assert_private) CLASS**
#
# @summary Allow kadmind to read the client configuration directories that krb5 labels `krb5_conf_t`
#
# `krb5::config` labels the directories it manages (a `config_dir` other than
# `/etc/krb5.conf.d`, and `/etc/krb5.conf.d` itself with `replace_krb5_conf`)
# `krb5_conf_t`. The stock EL8-EL10 policy has no rule allowing `kadmind_t` to
# read directories of that type, so `krb5::kdc` applies this module on hosts
# with SELinux enabled whenever `krb5::config` manages one of them.
#
# The directories under `/var/kerberos/krb5kdc` keep their default type,
# `krb5kdc_conf_t`, which the stock policy already lets both daemons read.
#
class krb5::kdc::selinux_hotfix {
  assert_private()

  $_selinux_mode = $facts.dig('os', 'selinux', 'current_mode')

  if $_selinux_mode and ($_selinux_mode != 'disabled') {
    simplib::assert_optional_dependency($module_name, 'vox_selinux')

    vox_selinux::module { 'krb5kdc_hotfix':
      ensure     => 'present',
      content_te => epp("${module_name}/selinux/krb5kdc_hotfix.te.epp"),
      builder    => 'simple',
      notify     => Class['krb5::kdc::service']
    }
  }
}

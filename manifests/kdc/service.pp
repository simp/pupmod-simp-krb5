# **NOTE: THIS IS A [PRIVATE](https://github.com/puppetlabs/puppetlabs-stdlib#assert_private) CLASS**
#
# @summary Manage the KRB5 services
#
# The `krb5kdc` and `kadmin` services are only managed when `ensure` or
# `enable` is set. When they are not managed, configuration changes are
# written but not loaded; restart the services to apply them:
#
# ```shell
# systemctl restart krb5kdc kadmin
# ```
#
# @param ensure  May be one of 'running' or 'stopped'. Unset leaves the
#   services' state alone.
# @param enable  If true, enable the services at boot time. Unset leaves the
#   services' boot setting alone.
#
# @author Trevor Vaughan <tvaughan@onyxpoint.com>
#
class krb5::kdc::service (
  Optional[String[1]] $ensure = undef,
  Optional[Boolean]   $enable = undef
) {
  assert_private()

  if $ensure =~ NotUndef or $enable =~ NotUndef {
    service { [
        'krb5kdc',
        'kadmin'
      ]:
        ensure     => $ensure,
        enable     => $enable,
        hasrestart => true,
        hasstatus  => true
    }
  }
}

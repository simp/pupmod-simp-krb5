# @summary Kerberos 5 management and manipulation
#
# This base class installs the packages for basic Kerberos client use. On its
# own it changes nothing else: every setting in `krb5::config` is unset by
# default, and an unset setting is left as the OS, the package or an
# administrator configured it.
#
# Settings are written one per file, as drop-ins in
# `krb5::config::config_dir` (`/etc/krb5.conf.d` by default, which the
# packaged `/etc/krb5.conf` already includes).
#
# To restore the configuration this module managed by default before 9.0.0,
# enforce the `simp:defaults` compliance profile:
#
# ```yaml
# compliance_engine::enforcement:
#   - simp:defaults
# ```
#
# @param ldap
#   Configure the system to incorporate LDAP components
#
#   * This presently does **not** set up the LDAP back-end for KRB5
#
# @param firewall
#   Use the SIMP iptables module to open the KDC ports when `krb5::kdc` is
#   included
#
#   * The `simp:defaults` profile sets this to follow `simp_options::firewall`
#
# @param rngd
#   Include the SIMP `rngd` class to provide entropy. By default `rngd` only
#   installs `rng-tools`; set `rngd::service_ensure` and `rngd::service_enable`
#   to run the service. When managing a KDC, `rngd` is ordered before the
#   realm initialization.
#
# @param enctypes
#   The default for the `permitted_enctypes`, `permitted_tgs_enctypes` and
#   `permitted_tkt_enctypes` settings in `krb5::config`
#
#   * Unset (the default): those settings are left alone, so the system crypto
#     policy (`/etc/krb5.conf.d/crypto-policies`) decides
#   * `absent`: remove the settings
#   * When set, the settings written to the default `config_dir` take
#     precedence over the system crypto policy. Make sure every enctype the
#     KDC issues keys for is permitted by the crypto policy in use (for
#     example, EL9 and EL10 in FIPS mode only permit
#     `aes256-cts-hmac-sha384-192` and `aes128-cts-hmac-sha256-128`).
#
# @author Trevor Vaughan <tvaughan@onyxpoint.com>
#
class krb5 (
  Boolean                                                $ldap     = simplib::lookup('simp_options::ldap', { 'default_value' => false }),
  Boolean                                                $firewall = false,
  Boolean                                                $rngd     = false,
  Optional[Variant[Array[String[1], 1], Enum['absent']]] $enctypes = undef,
) {
  simplib::assert_metadata($module_name)

  contain 'krb5::install'
  contain 'krb5::config'

  Class['krb5::install'] -> Class['krb5::config']
}

# **NOTE: THIS IS A [PRIVATE](https://github.com/puppetlabs/puppetlabs-stdlib#assert_private) CLASS**
#
# @summary Basic configuration of the MIT Kerberos client
#
# Every setting is unset by default, and an unset setting is left alone:
# whatever the OS, the package or an administrator configured stays in
# effect. A setting that is set is written to its own file in `$config_dir`,
# and `absent` removes that file.
#
# MIT Kerberos uses the **first** value it reads for a setting, and reads the
# files in an included directory in byte order. In the default `$config_dir`
# (`/etc/krb5.conf.d`, which the packaged `/etc/krb5.conf` includes before its
# own settings), each file is prefixed with `00_simp_` so that it is read
# before the system crypto policy (`crypto-policies`) and other packages'
# drop-ins. A setting made here therefore wins over the package defaults.
#
# Realm names are always written in upper case.
#
# @param config_dir
#   The directory the settings are written to
#
#   * `/etc/krb5.conf.d` (the default) needs no change to `/etc/krb5.conf`
#   * Any other directory is created and read after the files in
#     `/etc/krb5.conf.d`. Unless `replace_krb5_conf` is set, a
#     `/etc/krb5.conf.d/zz_simp_includedir` drop-in includes it.
#
# @param replace_krb5_conf
#   Replace `/etc/krb5.conf` with a file that only includes `/etc/krb5.conf.d`
#   and then `$config_dir`, and manage `/etc/krb5.conf.d`
#
#   * **Destructive:** this discards the settings that the package and any
#     administrator put in `/etc/krb5.conf`. This was the behavior before
#     9.0.0, and the `simp:defaults` profile restores it.
#
# @param purge_config_dir
#   Remove every file in `$config_dir` that Puppet does not manage
#
#   * **Destructive:** this removes files placed there by administrators,
#     other modules or earlier Puppet runs with different settings. This was
#     the behavior before 9.0.0, and the `simp:defaults` profile restores it.
#   * Not allowed when `$config_dir` is `/etc/krb5.conf.d`, which is shared
#     with the system crypto policy and other packages
#
# @param default_realm
#   The `default_realm` setting. Upcased when written.
#
# @param domain_realm_entries
#   `[domain_realm]` mappings, each domain mapped to its options
#
#   * `{}` maps the domain to `$default_realm`
#   * `realm` maps it to another realm
#   * `ensure => absent` removes the mapping
#   * Merged with the `deep` strategy, so Hiera layers can add or remove
#     single entries
#
# @param realm_domains
#   **Deprecated:** use `domain_realm_entries`. An Array of domains mapped to
#   `$default_realm`. Applied after `domain_realm_entries`, so it wins for a
#   domain listed in both; an entry starting with `--` removes that mapping.
#   This parameter will be removed in the next major release.
#
# @param dns_lookup_realm
#   The `dns_lookup_realm` setting: use DNS TXT records to look up the realm
#
# @param dns_lookup_kdc
#   The `dns_lookup_kdc` setting: use DNS SRV records to look up the KDC
#
# @param renew_lifetime
#   The `renew_lifetime` setting: the default renewable lifetime for initial
#   tickets, as a krb5 time duration
#   @see https://web.mit.edu/kerberos/krb5-latest/doc/basic/date_format.html#duration
#
# @param forwardable
#   The `forwardable` setting: make initial tickets forwardable by default.
#   This is needed for SSH GSSAPI delegation.
#
# @param clockskew
#   The `clockskew` setting: the maximum clock skew, in seconds, before a
#   message is considered invalid
#
# @param permitted_tgs_enctypes
#   The `permitted_tgs_enctypes` setting. Defaults to `krb5::enctypes`.
#
# @param permitted_tkt_enctypes
#   The `permitted_tkt_enctypes` setting. Defaults to `krb5::enctypes`.
#
# @param permitted_enctypes
#   The `permitted_enctypes` setting. Defaults to `krb5::enctypes`.
#
#   * When unset, the system crypto policy decides
#
# @author Trevor Vaughan <tvaughan@onyxpoint.com>
#
class krb5::config (
  Stdlib::Absolutepath                                   $config_dir             = '/etc/krb5.conf.d',
  Boolean                                                $replace_krb5_conf      = false,
  Boolean                                                $purge_config_dir       = false,
  Optional[String[1]]                                    $default_realm          = undef,
  Hash[String[1], Krb5::DomainRealmOptions]              $domain_realm_entries   = {},
  Array[String[1]]                                       $realm_domains          = [],
  Optional[Variant[Boolean, Enum['absent']]]             $dns_lookup_realm       = undef,
  Optional[Variant[Boolean, Enum['absent']]]             $dns_lookup_kdc         = undef,
  Optional[String[1]]                                    $renew_lifetime         = undef,
  Optional[Variant[Boolean, Enum['absent']]]             $forwardable            = undef,
  Optional[Variant[Integer[0], Enum['absent']]]          $clockskew              = undef,
  Optional[Variant[Array[String[1], 1], Enum['absent']]] $permitted_tgs_enctypes = $krb5::enctypes,
  Optional[Variant[Array[String[1], 1], Enum['absent']]] $permitted_tkt_enctypes = $krb5::enctypes,
  Optional[Variant[Array[String[1], 1], Enum['absent']]] $permitted_enctypes     = $krb5::enctypes,
) inherits krb5 {
  assert_private()

  $_package_dir = '/etc/krb5.conf.d'
  $_config_dir = $config_dir.regsubst('/+$', '')
  $_in_package_dir = ($_config_dir == $_package_dir)

  if $purge_config_dir and $_in_package_dir {
    fail("krb5::config: purge_config_dir cannot be used when config_dir is '${_package_dir}', which holds the system crypto policy and other packages' settings")
  }

  if $renew_lifetime =~ String and $renew_lifetime != 'absent' {
    krb5::validate_time_duration($renew_lifetime)
  }

  unless empty($realm_domains) {
    deprecation(
      'krb5::config::realm_domains',
      "${module_name}: 'krb5::config::realm_domains' is deprecated and will be removed in the next major release; use 'krb5::config::domain_realm_entries' instead.",
      false
    )
  }

  if $replace_krb5_conf {
    file { $_package_dir:
      ensure  => 'directory',
      owner   => 'root',
      group   => 'root',
      mode    => '0644',
      seltype => 'krb5_conf_t',
      before  => File['/etc/krb5.conf'],
    }

    $_includes = $_in_package_dir ? {
      true    => [$_package_dir],
      default => [$_package_dir, $_config_dir],
    }

    # The header is the one written before 9.0.0, except for its precedence
    # note: MIT Kerberos uses the *first* value it reads for a setting.
    $_header = @(HEADER)
      # This file managed by Puppet
      # Any changes made will be reverted at the next run
      # If you wish to `enhance` the Puppet managed settings, add your settings to
      # /etc/krb5.conf.d.
      #
      # Please be aware though, that the first item in the includedir list below
      # will be authoritative for any given option.

      | HEADER

    file { '/etc/krb5.conf':
      ensure  => 'file',
      owner   => 'root',
      group   => 'root',
      mode    => '0644',
      content => "${_header}${_includes.map |$dir| { "includedir ${dir}\n" }.join}",
      # MIT Kerberos fails to load a profile that includes a missing directory
      require => File[$_includes],
    }

    # /etc/krb5.conf includes $config_dir itself, so a drop-in written for an
    # earlier config_dir would only include a directory nothing manages.
    file { "${_package_dir}/zz_simp_includedir":
      ensure => 'absent',
    }
  }
  elsif !$_in_package_dir {
    # The packaged /etc/krb5.conf includes /etc/krb5.conf.d first, so this
    # makes it read $config_dir after the other drop-ins there.
    file { "${_package_dir}/zz_simp_includedir":
      ensure  => 'file',
      owner   => 'root',
      group   => 'root',
      mode    => '0644',
      seltype => 'krb5_conf_t',
      content => "includedir ${_config_dir}\n",
      require => File[$_config_dir],
    }
  }

  unless $_in_package_dir {
    $_purge = $purge_config_dir ? {
      true    => { 'recurse' => true, 'purge' => true },
      default => {},
    }

    file { $_config_dir:
      ensure  => 'directory',
      owner   => 'root',
      group   => 'root',
      mode    => '0644',
      seltype => 'krb5_conf_t',
      *       => $_purge,
    }
  }

  include 'krb5::config::default_settings'
}

# **NOTE: THIS IS A [PRIVATE](https://github.com/puppetlabs/puppetlabs-stdlib#assert_private) CLASS**
#
# @summary Provides the necessary structure to manage the Kerberos 5 KDC on a given system.
#
# The variables used here can be found in kdc.conf(5).
#
# Every setting is unset, and every destructive or bootstrapping action is
# off, by default.
#
# The KDC uses the **last** value it reads for a setting, and reads
# `/etc/krb5.conf` (and its includes) after `kdc.conf`. When this module
# writes to `krb5::kdc::config_dir`, it appends an `includedir` line for that
# directory to the end of `kdc.conf`, so the module's settings win over the
# ones above that line.
#
# Any variable *not* covered here can be managed using file resources.
#
# @example Add Your Own Custom Config Snippet
#   class my_krb5kdc {
#     include 'krb5::kdc'
#
#     file { "${krb5::kdc::config_dir}/my_snippet__custom":
#       content => "My Custom Content"
#     }
#
#     Class['krb5::kdc'] -> Class['my_krb5kdc']
#     Class['my_krb5kdc'] ~> Class['krb5::kdc::service']
#   }
#
# @param kdb5_password
#   The password used to create the principal database
#
#   * Only used when the database is created (see `initialize_database`)
#   * When unset, a password is generated with `simplib::passgen`
#   * If this password is changed, there will be **no** effect unless the
#     password file is physically removed from the system
#
#   @note For safety, the Principal database will *not* be rebuilt unless it is
#     physically absent from the system
#
# @param kdc_ports
#   The `kdc_ports` setting: the UDP ports on which the KDC should listen.
#   `absent` removes the setting; an empty Array writes nothing, as unset
#   does.
#
# @param kdc_tcp_ports
#   The `kdc_tcp_ports` setting: the TCP ports on which the KDC should
#   listen. `absent` removes the setting; an empty Array writes nothing, as
#   unset does.
#
# @param initialize_database
#   Create the principal database, with `kdb5_util create -s`, if it does not
#   exist
#
#   * The database is created for the `default_realm` in `/etc/krb5.conf`.
#     Without one, `kdb5_util` fails, and `krb5kdc` and `kadmind` refuse to
#     start, so set `krb5::config::default_realm` unless it is already
#     configured. Before 9.0.0 it defaulted to the domain.
#   * Also done when `krb5::kdc::auto_initialize` is set. Then, if
#     `krb5::config::default_realm` is unset, the database is created for
#     `krb5::kdc::auto_realm` instead.
#
# @param replace_kdc_conf
#   Replace `kdc.conf` with a file that only includes a `kdc.conf.d`
#   directory (which is created) and then `krb5::kdc::config_dir`
#
#   * **Destructive:** this discards the settings that the package and any
#     administrator put in `kdc.conf`. This was the behavior before 9.0.0,
#     and the `simp:defaults` profile restores it.
#   * When unset, an `includedir` line is added to the end of the existing
#     `kdc.conf` instead, when this module writes to `krb5::kdc::config_dir`
#
# @param purge_config_dir
#   Remove every file in `krb5::kdc::config_dir` that Puppet does not manage
#
#   * **Destructive:** this removes files placed there by administrators,
#     other modules or earlier Puppet runs with different settings. This was
#     the behavior before 9.0.0, and the `simp:defaults` profile restores it.
#
# @param remove_default_acl
#   Remove the example `*/admin@EXAMPLE.COM` entry from
#   `/var/kerberos/krb5kdc/kadm5.acl`
#
# @author Trevor Vaughan <tvaughan@onyxpoint.com>
#
class krb5::kdc::config (
  Optional[String[1]]                                       $kdb5_password       = undef,
  Optional[Variant[Array[Simplib::Port], Enum['absent']]]    $kdc_ports           = undef,
  Optional[Variant[Array[Simplib::Port], Enum['absent']]]    $kdc_tcp_ports       = undef,
  Boolean                                                   $initialize_database = false,
  Boolean                                                   $replace_kdc_conf    = false,
  Boolean                                                   $purge_config_dir    = false,
  Boolean                                                   $remove_default_acl  = false,
) inherits krb5::kdc {
  assert_private()

  $_trusted_nets = getvar('krb5::kdc::trusted_nets')
  $_config_dir = getvar('krb5::kdc::config_dir')
  $_firewall = getvar('krb5::kdc::firewall')
  $_base_config_dir = dirname($_config_dir)
  $_include_config_dir = $_config_dir.regsubst('/+$', '')
  $_kdb5_credential_file = "${_base_config_dir}/.princ_db_creds"

  # The ports the KDC listens on, for the firewall rules. Without a setting,
  # the packaged kdc.conf uses port 88. An empty Array opens no ports, as
  # before 9.0.0.
  $effective_kdc_ports = $kdc_ports ? { Array => $kdc_ports, default => [88] }
  $effective_kdc_tcp_ports = $kdc_tcp_ports ? { Array => $kdc_tcp_ports, default => [88] }

  if $_firewall { include 'krb5::kdc::firewall' }

  if $replace_kdc_conf {
    # The content written before 9.0.0. The KDC uses the last value it reads
    # for a setting, so its precedence note is correct.
    file { "${_base_config_dir}/kdc.conf":
      ensure  => 'file',
      owner   => 'root',
      group   => 'root',
      mode    => '0600',
      content => "# This file managed by Puppet
# Any changes made will be reverted at the next run
# If you wish to `enhance` the Puppet managed settings, add your settings to
# ${_base_config_dir}/kdc.conf.d.
#
# Please be aware though, that the last item in the includedir list below will
# be authoritative for any given option.

includedir ${_base_config_dir}/kdc.conf.d
includedir ${_config_dir}\n",
      # MIT Kerberos fails to load a profile that includes a missing directory
      require => File["${_base_config_dir}/kdc.conf.d", $_include_config_dir],
    }

    file { "${_base_config_dir}/kdc.conf.d":
      ensure => 'directory',
      owner  => 'root',
      group  => 'root',
      mode   => '0600'
    }
  }

  $_ports = {
    'kdcdefaults:kdc_ports'     => $kdc_ports,
    'kdcdefaults:kdc_tcp_ports' => $kdc_tcp_ports,
  }.filter |$setting, $value| { !($value =~ Undef or $value == []) }

  # Removing a setting needs no includedir; only writing one does.
  $_writes_ports = !empty($_ports.filter |$setting, $value| { $value =~ Array })

  if $replace_kdc_conf or $purge_config_dir or $_writes_ports {
    include 'krb5::kdc::include_config_dir'
  }

  if $initialize_database or $krb5::kdc::auto_initialize {
    $_kdb5_password = $kdb5_password ? {
      undef   => simplib::passgen('kdb5kdc', { 'length' => 1024 }),
      default => $kdb5_password,
    }

    file { $_kdb5_credential_file:
      ensure  => 'file',
      owner   => 'root',
      group   => 'root',
      mode    => '0600',
      replace => false,
      content => $_kdb5_password,
    }

    # kdb5_util uses the default realm from krb5.conf. Without one, name the
    # realm that auto_initialize serves.
    $_realm_option = ($krb5::kdc::auto_initialize and getvar('krb5::config::default_realm') =~ Undef) ? {
      true    => " -r ${upcase($krb5::kdc::auto_realm)}",
      default => '',
    }

    exec { 'initialize_principal_database':
      command => "cat ${_kdb5_credential_file} | kdb5_util create${_realm_option} -s -P -",
      creates => "${_base_config_dir}/principal",
      require => File[$_kdb5_credential_file],
      path    => ['/sbin','/bin','/usr/sbin','/usr/bin']
    }

    Krb5::Setting <| |> ~> Exec['initialize_principal_database']
  }

  $_ports.each |String $setting, $value| {
    $_ensure = $value ? { 'absent' => 'absent', default => 'present' }
    $_value = $value ? { Array => join($value, ','), default => $value }

    krb5::setting { $setting:
      ensure   => $_ensure,
      value    => $_value,
      target   => $_config_dir,
      filemode => '0600',
      seltype  => 'krb5kdc_conf_t',
    }
  }

  if $remove_default_acl {
    krb5_acl { 'remove_default':
      ensure         => 'absent',
      principal      => '*/admin@EXAMPLE.COM',
      operation_mask => '*'
    }
  }
}

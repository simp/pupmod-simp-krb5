# **NOTE: THIS IS A [PRIVATE](https://github.com/puppetlabs/puppetlabs-stdlib#assert_private) CLASS**
#
# @summary Create `krb5::kdc::config_dir` and have the KDC read it
#
# Included by whatever writes to `krb5::kdc::config_dir`: KDC settings in
# `krb5::kdc::config` and every `krb5::kdc::realm`.
#
# Unless `krb5::kdc::config::replace_kdc_conf` is set, an `includedir` line is
# added to the end of the existing `kdc.conf`. The KDC uses the last value it
# reads for a setting, so the settings in `krb5::kdc::config_dir` take
# precedence over the ones above that line.
#
class krb5::kdc::include_config_dir {
  assert_private()

  $_config_dir = $krb5::kdc::config_dir.regsubst('/+$', '')
  $_base_config_dir = dirname($_config_dir)

  $_purge = $krb5::kdc::config::purge_config_dir ? {
    true    => { 'recurse' => true, 'purge' => true },
    default => {},
  }

  file { $_config_dir:
    ensure  => 'directory',
    owner   => 'root',
    group   => 'root',
    mode    => '0600',
    require => Package['krb5-server'],
    *       => $_purge,
  }

  unless $krb5::kdc::config::replace_kdc_conf {
    file_line { 'kdc.conf includedir':
      path    => "${_base_config_dir}/kdc.conf",
      line    => "includedir ${_config_dir}",
      match   => "^\\s*includedir\\s+${regexpescape($_config_dir)}/*\\s*$",
      require => [Package['krb5-server'], File[$_config_dir]],
    }
  }

  Class['krb5::kdc::include_config_dir'] ~> Class['krb5::kdc::service']
  Class['krb5::kdc::include_config_dir'] -> Exec <| title == 'initialize_principal_database' |>
}

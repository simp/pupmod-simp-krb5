# **NOTE: THIS IS A [PRIVATE](https://github.com/puppetlabs/puppetlabs-stdlib#assert_private) CLASS**
#
# @summary Write the `krb5::config` settings that are set
#
# Each setting that is not `undef` gets its own `krb5::setting` file; `absent`
# removes that file. Unset settings declare nothing.
#
# This is a separate, included (not contained) class because every
# `krb5::setting` is ordered after `Class['krb5']`.
#
# @author Trevor Vaughan <tvaughan@onyxpoint.com>
class krb5::config::default_settings {
  assert_private()

  $_target = $krb5::config::config_dir
  $_default_realm = $krb5::config::default_realm ? {
    undef    => undef,
    'absent' => 'absent',
    default  => upcase($krb5::config::default_realm),
  }

  $_settings = {
    'libdefaults:default_realm'          => $_default_realm,
    'libdefaults:dns_lookup_realm'       => $krb5::config::dns_lookup_realm,
    'libdefaults:dns_lookup_kdc'         => $krb5::config::dns_lookup_kdc,
    'libdefaults:renew_lifetime'         => $krb5::config::renew_lifetime,
    'libdefaults:forwardable'            => $krb5::config::forwardable,
    'libdefaults:clockskew'              => $krb5::config::clockskew,
    'libdefaults:permitted_tgs_enctypes' => $krb5::config::permitted_tgs_enctypes,
    'libdefaults:permitted_tkt_enctypes' => $krb5::config::permitted_tkt_enctypes,
    'libdefaults:permitted_enctypes'     => $krb5::config::permitted_enctypes,
  }

  $_settings.each |String $setting, $value| {
    unless $value =~ Undef {
      $_ensure = $value ? { 'absent' => 'absent', default => 'present' }
      $_value = $value ? { Array => join($value, ','), default => $value }

      krb5::setting { $setting:
        ensure => $_ensure,
        value  => $_value,
        target => $_target,
      }
    }
  }

  # Deprecated Array entries are applied last, so old site data still wins.
  $_legacy_domains = $krb5::config::realm_domains.reduce({}) |$memo, $domain| {
    $memo + ($domain =~ /^--/ ? {
        true    => { $domain.regsubst(/^--/, '') => { 'ensure' => 'absent' } },
        default => { $domain => {} },
    })
  }

  ($krb5::config::domain_realm_entries + $_legacy_domains).each |String $domain, Hash $options| {
    $_ensure = pick($options['ensure'], 'present')

    if $_ensure == 'absent' {
      $_realm = ''
    }
    elsif $options['realm'] {
      $_realm = upcase($options['realm'])
    }
    elsif $_default_realm =~ String and $_default_realm != 'absent' {
      $_realm = $_default_realm
    }
    else {
      fail("krb5::config: the [domain_realm] entry for '${domain}' has no 'realm', and krb5::config::default_realm is not set")
    }

    krb5::setting::domain_realm { $domain:
      ensure => $_ensure,
      realm  => $_realm,
      target => $_target,
    }
  }
}

# @summary Options for one entry of `krb5::config::domain_realm_entries`
#
# An empty Hash means `{ ensure => present }`, mapped to
# `krb5::config::default_realm`. New options are added here as Optional keys,
# so existing data keeps validating.
#
# @example Map a domain to a specific realm, and remove another mapping
#   krb5::config::domain_realm_entries:
#     '.example.com':
#       realm: EXAMPLE.COM
#     'old.example.com':
#       ensure: absent
#
type Krb5::DomainRealmOptions = Struct[{
    Optional['ensure'] => Enum['present', 'absent'],
    Optional['realm']  => String[1],
}]

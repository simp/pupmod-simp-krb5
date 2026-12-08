# @summary The necessary structure to manage the Kerberos 5 KDC on a given system.
#
# On its own, this class only installs the KDC packages. The services, the
# principal database, the default realm, the KDC settings and the host keytabs
# are each managed only when their parameters are set. The `simp:defaults`
# compliance profile restores the fully automated KDC this class set up by
# default before 9.0.0.
#
# The variables used here can be found in ``kdc.conf(5)``.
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
# @param trusted_nets  An Array of hostnames or IP
#   addresses that are allowed into this system. Only used by the IPTables
#   settings.
# @param config_dir  The path to the Puppet managed config files.
# @param ldap  If set, configure the system to incorporate LDAP
#   components.
#   @note This presently does not set up the LDAP back-end for KRB5
# @param firewall  If set, use the SIMP iptables module.
# @param rngd  If set, include the `rngd` class for entropy and order it before
#   the realm initialization.
# @param auto_initialize  If set, create a default realm and do all
#   necessary work to set up the environment for production. This also
#   creates the principal database (see
#   `krb5::kdc::config::initialize_database`).
#
#   * `krb5kdc` and `kadmind` serve the `default_realm` in `/etc/krb5.conf`,
#     and refuse to start without one, so set `krb5::config::default_realm`
#     to `$auto_realm` (the `simp:defaults` profile does) unless it is
#     already configured. When `krb5::config::default_realm` is unset, the
#     database and admin principal are created for `$auto_realm`.
#   @note This will simply use the system defaults. If you want something other
#     than that, you'll need to call the `krb5::kdc::realm` define directly.
#
#     If you select this, this *will* automatically initialize your Kerberos
#     database and prepare your system to run.
# @param auto_realm  If $auto_initialize is set, then use this string
#   as your default Kerberos Realm.
# @param auto_management_principal  If $auto_initialize is set, then
#   use this string as the primary Kerberos principal name for the default Realm.
# @param auto_generate_host_keytabs  If set, create keytabs for all
#   hosts that Puppet currently knows about.
#   @note Host Principals are identified by having a 'host/<fqdn>' entry in the
#     list of principals. Any host without one of these entries
#     *will be ignored*.
#
#     This is *not* dependent on `$auto_initialize`! You may want to toggle
#     some of the parameters in the `krb5::kdc::auto_keytabs` class to tailor
#     the generation.
#
#     This capability expects a `${module_name}_files` module to be present in
#     the environment's module path. It is **not** recommended that you place
#     this module inside of the standard module path. Instead, the containing
#     directory should be added to the `modulepath` directive of your
#     `environment.conf`.
#      @see https://docs.puppet.com/puppet/4.5/reference/config_file_environment.html
#        With the `${module_name}_files` module, you should also have a section in
#        your Puppet auth.conf that looks something like the following and is
#        placed **before** the `path /file` stanza.
#
#     @example auth.conf update
#       # Restrict access to a directory that matches the hostname
#       # Example: /environments/production/krb5_files/files/my.host.name.domain
#
#       path ~ ^/file_(metadata|content)/modules/krb5_files/([^/]+)
#       allow $2
#
# @author Trevor Vaughan <tvaughan@onyxpoint.com>
#
class krb5::kdc (
  Simplib::Netlist     $trusted_nets               = simplib::lookup('simp_options::trusted_nets', { 'default_value' => ['127.0.0.1', '::1'] }),
  Stdlib::Absolutepath $config_dir                 = '/var/kerberos/krb5kdc/kdc.conf.simp.d',
  Boolean              $ldap                       = $krb5::ldap,
  Boolean              $firewall                   = $krb5::firewall,
  Boolean              $rngd                       = $krb5::rngd,
  Boolean              $auto_initialize            = false,
  String               $auto_realm                 = $facts['networking']['domain'],
  String               $auto_management_principal  = 'puppet_auto',
  Boolean              $auto_generate_host_keytabs = false
) inherits krb5 {
  simplib::assert_metadata($module_name)

  if $rngd { include 'rngd' }

  contain 'krb5::kdc::install'
  contain 'krb5::kdc::config'
  contain 'krb5::kdc::service'

  Class['krb5'] -> Class['krb5::kdc']
  Class['krb5::kdc::install'] ~> Class['krb5::kdc::config']
  Class['krb5::kdc::install'] ~> Class['krb5::kdc::service']
  Class['krb5::kdc::config'] ~> Class['krb5::kdc::service']

  # krb5::config labels the client configuration directories it manages
  # krb5_conf_t, which the stock policy does not let kadmind read.
  if $krb5::config::replace_krb5_conf or ($krb5::config::config_dir.regsubst('/+$', '') != '/etc/krb5.conf.d') {
    contain 'krb5::kdc::selinux_hotfix'

    Class['krb5::kdc::install'] -> Class['krb5::kdc::selinux_hotfix']
  }

  if $auto_initialize {
    krb5::kdc::realm { $auto_realm:
      initialize     => $auto_initialize,
      auto_principal => $auto_management_principal
    }

    # Unfortunate, but we need to make sure that we don't conflict with an
    # existing declaration of this realm from the client delcaration.
    # While there are rare cases where you don't want a KDC to be its own
    # client, they do exist given the nature of cross-realm trust capabilites.

    if !defined(Krb5::Setting::Realm[$auto_realm]) {
      krb5::setting::realm { $auto_realm:
        admin_server => $facts['networking']['fqdn']
      }
    }

    # The realm's configuration is written before the principal database is
    # created (see krb5::kdc::realm), so the realm is not ordered after all of
    # krb5::kdc::config.
    Class['krb5::kdc::install'] -> Krb5::Kdc::Realm[$auto_realm]
    Krb5::Kdc::Realm[$auto_realm] ~> Class['krb5::kdc::service']

    if $rngd {
      Class['rngd'] -> Krb5::Kdc::Realm[$auto_realm]
    }
  }

  if $auto_generate_host_keytabs {
    include 'krb5::kdc::auto_keytabs'

    Class['krb5::kdc::service'] -> Class['krb5::kdc::auto_keytabs']
  }

  # Ensure that all settings are applied prior to the KDC starting
  #
  # This has to be separated due to the same setting code being used on the
  # server and client.

  Krb5::Setting <| |> ~> Class['krb5::kdc::service']
}

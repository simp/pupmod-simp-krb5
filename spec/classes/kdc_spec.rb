# frozen_string_literal: true

require 'spec_helper'

shared_examples_for 'firewall' do
  it { is_expected.to contain_class('iptables') }
  it { is_expected.to create_iptables__listen__tcp_stateful('allow_kdc') }
  it { is_expected.to create_iptables__listen__udp('allow_kdc') }
  it { is_expected.to create_iptables__listen__udp('allow_kadmind') }
  it { is_expected.to create_iptables__listen__tcp_stateful('allow_kadmind') }
end

describe 'krb5::kdc' do
  on_supported_os.each do |os, os_facts|
    context "on #{os}" do
      let(:facts) { os_facts }
      let(:domain) { facts[:networking][:domain] }
      let(:selinux) { !os_facts.dig(:os, :selinux, :current_mode).nil? && os_facts.dig(:os, :selinux, :current_mode) != 'disabled' }

      # Regression guard for the safe default: a bare include installs the
      # packages and declares nothing else.
      context 'with default parameters' do
        it { is_expected.to compile.with_all_deps }
        it { is_expected.to create_class('krb5::kdc::install') }
        it { is_expected.to create_class('krb5::kdc::config') }
        it { is_expected.to create_class('krb5::kdc::service') }
        it { is_expected.to contain_package('krb5-server') }
        it { is_expected.not_to contain_package('krb5-server-ldap') }

        it 'declares no files, execs, services, ACLs or keytabs' do
          types = catalogue.resources.map(&:type).uniq
          expect(types).not_to include('File', 'File_line', 'Exec', 'Service', 'Krb5_acl', 'Krb5kdc_auto_keytabs', 'Krb5::Setting', 'Krb5::Kdc::Realm', 'Vox_selinux::Module')
        end

        it { is_expected.not_to contain_class('krb5::kdc::include_config_dir') }
        it { is_expected.not_to contain_class('krb5::kdc::selinux_hotfix') }
        it { is_expected.not_to contain_class('krb5::kdc::auto_keytabs') }
        it { is_expected.not_to contain_class('krb5::kdc::firewall') }
      end

      context 'with only kdc_ports set' do
        let(:hieradata) { 'kdc_ports_only' }

        it { is_expected.to compile.with_all_deps }

        it {
          is_expected.to create_file('/var/kerberos/krb5kdc/kdc.conf.simp.d/kdcdefaults-kdc_ports__setting')
            .with_content("[kdcdefaults]\n  kdc_ports = 88,750\n")
        }

        it { is_expected.to create_file('/var/kerberos/krb5kdc/kdc.conf.simp.d').with_ensure('directory').without_purge }

        it 'adds the directory to the end of the packaged kdc.conf' do
          is_expected.to create_file_line('kdc.conf includedir').with(
            path: '/var/kerberos/krb5kdc/kdc.conf',
            line: 'includedir /var/kerberos/krb5kdc/kdc.conf.simp.d',
            require: ['Package[krb5-server]', 'File[/var/kerberos/krb5kdc/kdc.conf.simp.d]'],
          )
        end

        it { is_expected.to contain_class('krb5::kdc::include_config_dir').that_notifies('Class[krb5::kdc::service]') }
        it { is_expected.not_to contain_file('/var/kerberos/krb5kdc/kdc.conf') }
        it { is_expected.not_to contain_exec('initialize_principal_database') }
        it { is_expected.not_to contain_service('krb5kdc') }

        # kdc.conf.simp.d keeps its default krb5kdc_conf_t type, which the
        # stock policy already lets both daemons read.
        it { is_expected.not_to contain_class('krb5::kdc::selinux_hotfix') }
      end

      context 'with empty kdc_ports and kdc_tcp_ports' do
        let(:hieradata) { 'kdc_ports_empty' }

        it { is_expected.to compile.with_all_deps }
        it { is_expected.not_to contain_krb5__setting('kdcdefaults:kdc_ports') }
        it { is_expected.not_to contain_krb5__setting('kdcdefaults:kdc_tcp_ports') }
        it { is_expected.not_to contain_class('krb5::kdc::include_config_dir') }
      end

      context 'with kdc_ports absent' do
        let(:hieradata) { 'kdc_ports_absent' }

        it { is_expected.to compile.with_all_deps }
        it { is_expected.to create_file('/var/kerberos/krb5kdc/kdc.conf.simp.d/kdcdefaults-kdc_ports__setting').with_ensure('absent') }

        # Removing a setting doesn't need the includedir
        it { is_expected.not_to contain_class('krb5::kdc::include_config_dir') }
        it { is_expected.not_to contain_file_line('kdc.conf includedir') }
      end

      context 'with a client config_dir that krb5 labels krb5_conf_t' do
        let(:hieradata) { 'krb5_custom_config_dir' }

        it { is_expected.to compile.with_all_deps }

        it 'applies the SELinux hotfix only where SELinux is enabled' do
          if selinux
            is_expected.to create_vox_selinux__module('krb5kdc_hotfix').with_content_te(%r{allow kadmind_t krb5_conf_t:dir \{ read open getattr \};})
          else
            is_expected.not_to contain_vox_selinux__module('krb5kdc_hotfix')
          end
        end
      end

      context 'with service management' do
        let(:hieradata) { 'kdc_service' }

        it { is_expected.to compile.with_all_deps }
        it { is_expected.to create_service('krb5kdc').with_ensure('running').with_enable(true) }
        it { is_expected.to create_service('kadmin').with_ensure('running').with_enable(true) }
      end

      context 'with only service enable set' do
        let(:hieradata) { 'kdc_service_enable_only' }

        it { is_expected.to compile.with_all_deps }
        it { is_expected.to create_service('krb5kdc').with_ensure(nil).with_enable(true) }
      end

      context 'with initialize_database' do
        let(:hieradata) { 'kdc_initialize_database' }

        it { is_expected.to compile.with_all_deps }
        it { is_expected.to create_file('/var/kerberos/krb5kdc/.princ_db_creds').with_replace(false).with_content('notarealpassword') }

        it {
          is_expected.to create_exec('initialize_principal_database')
            .with_creates('/var/kerberos/krb5kdc/principal')
            .that_requires('File[/var/kerberos/krb5kdc/.princ_db_creds]')
        }

        # Without auto_initialize there is no realm to name, so kdb5_util uses
        # the default realm, as before 9.0.0.
        it { is_expected.to create_exec('initialize_principal_database').with_command('cat /var/kerberos/krb5kdc/.princ_db_creds | kdb5_util create -s -P -') }
      end

      context 'with only auto_initialize set' do
        let(:hieradata) { 'kdc_auto_initialize_only' }
        let(:realm) { facts[:networking][:domain].upcase }

        it { is_expected.to compile.with_all_deps }

        it 'names the realm, since krb5.conf has no default_realm' do
          is_expected.to create_exec('initialize_principal_database')
            .with_command("cat /var/kerberos/krb5kdc/.princ_db_creds | kdb5_util create -r #{realm} -s -P -")
          is_expected.to create_exec('add_admin_principal_puppet_auto').with_command(%r{\Akadmin.local -r #{realm} -q 'addprinc })
          is_expected.to create_exec('add_admin_principal_puppet_auto').with_unless(%r{\Akadmin.local -r #{realm} -q 'get_principal })
          is_expected.to create_exec('create_admin_principal_puppet_auto_keytab').with_command(%r{\Akadmin.local -r #{realm} -q 'ktadd })
        end
      end

      context 'with auto_initialize and krb5::config::default_realm set' do
        let(:hieradata) { 'kdc_auto_initialize_default_realm' }

        it { is_expected.to compile.with_all_deps }

        it 'uses the default realm, as before 9.0.0' do
          is_expected.to create_exec('initialize_principal_database')
            .with_command('cat /var/kerberos/krb5kdc/.princ_db_creds | kdb5_util create -s -P -')
          is_expected.to create_exec('add_admin_principal_puppet_auto').with_command(%r{\Akadmin.local -q 'addprinc })
          is_expected.to create_exec('create_admin_principal_puppet_auto_keytab').with_command(%r{\Akadmin.local -q 'ktadd })
        end
      end

      context 'with replace_kdc_conf and purge_config_dir' do
        let(:hieradata) { 'kdc_replace_and_purge' }

        it { is_expected.to compile.with_all_deps }

        it {
          is_expected.to create_file('/var/kerberos/krb5kdc/kdc.conf')
            .with_content(%r{\A# This file managed by Puppet\n.*\nincludedir /var/kerberos/krb5kdc/kdc.conf.d\nincludedir /var/kerberos/krb5kdc/kdc.conf.simp.d\n\z}m)
        }

        it { is_expected.to create_file('/var/kerberos/krb5kdc/kdc.conf.d').with_ensure('directory') }
        it { is_expected.to create_file('/var/kerberos/krb5kdc/kdc.conf.simp.d').with_purge(true).with_recurse(true) }

        it {
          is_expected.to create_file('/var/kerberos/krb5kdc/kdc.conf')
            .that_requires(['File[/var/kerberos/krb5kdc/kdc.conf.d]', 'File[/var/kerberos/krb5kdc/kdc.conf.simp.d]'])
        }
        it { is_expected.not_to contain_file_line('kdc.conf includedir') }
      end

      context 'with remove_default_acl' do
        let(:hieradata) { 'kdc_remove_default_acl' }

        it { is_expected.to compile.with_all_deps }
        it { is_expected.to create_krb5_acl('remove_default').with_ensure('absent').with_principal('*/admin@EXAMPLE.COM') }
      end

      context 'with auto_initialize' do
        let(:params) { { auto_initialize: true } }

        it { is_expected.to compile.with_all_deps }
        it { is_expected.to create_krb5__kdc__realm(domain).with_initialize(true) }
        it { is_expected.to create_krb5__setting__realm(domain).with_admin_server(facts[:networking][:fqdn]) }

        it 'creates the principal database, which auto_initialize needs' do
          is_expected.to create_exec('initialize_principal_database')
        end

        it 'writes the realm before creating the database, and initializes the realm after' do
          realm_file = "/var/kerberos/krb5kdc/kdc.conf.simp.d/#{domain.tr('.', '-')}__realm"
          is_expected.to create_file(realm_file).that_comes_before('Exec[initialize_principal_database]')
          is_expected.to create_file_line('kdc.conf includedir').that_comes_before('Exec[initialize_principal_database]')
          is_expected.to create_exec('add_admin_principal_puppet_auto').that_requires('Exec[initialize_principal_database]')
          is_expected.to create_krb5_acl("#{domain}_puppet_auto_admin").that_requires('Exec[initialize_principal_database]')
        end

        it { is_expected.not_to contain_class('krb5::kdc::auto_keytabs') }
      end

      context 'with auto_generate_host_keytabs' do
        let(:params) { { auto_generate_host_keytabs: true } }

        it { is_expected.to compile.with_all_deps }
        it { is_expected.to create_krb5kdc_auto_keytabs('__default__').with(realms: domain, purge: true) }
      end

      context 'with rngd = true' do
        let(:params) { { rngd: true, auto_initialize: true } }

        it { is_expected.to compile.with_all_deps }
        it { is_expected.to contain_class('rngd').that_comes_before("Krb5::Kdc::Realm[#{domain}]") }
      end

      context 'with firewall = true and ldap = true' do
        let(:params) { { firewall: true, ldap: true } }

        it { is_expected.to compile.with_all_deps }
        it { is_expected.to contain_package('krb5-server-ldap') }
        it { is_expected.to contain_class('krb5::kdc::firewall') }
        it_behaves_like 'firewall'

        # Without kdc_ports, the packaged kdc.conf listens on port 88
        it { is_expected.to create_iptables__listen__udp('allow_kdc').with_dports([88]) }
        it { is_expected.to create_iptables__listen__tcp_stateful('allow_kdc').with_dports([88]) }
      end

      context 'when including the krb5::client class first' do
        let(:pre_condition) { 'include krb5::client' }
        let(:params) { { auto_initialize: true } }

        it { is_expected.to compile.with_all_deps }
        it { is_expected.to create_krb5__setting__realm(domain) }
      end
    end
  end
end

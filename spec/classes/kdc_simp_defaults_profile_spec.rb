# frozen_string_literal: true

require 'spec_helper'

# Tests the `simp:defaults` compliance profile for the KDC: with
# `compliance_engine::enforcement: [simp:defaults]` in Hiera, a bare
# `include krb5::kdc` must reproduce the KDC the module set up by default
# before 9.0.0, except for haveged. The profile data itself is checked in
# simp_defaults_profile_spec.rb.
describe 'krb5::kdc' do
  # Byte for byte what 8.x wrote
  let(:kdc_conf_8x) do
    <<~KDC_CONF
      # This file managed by Puppet
      # Any changes made will be reverted at the next run
      # If you wish to `enhance` the Puppet managed settings, add your settings to
      # /var/kerberos/krb5kdc/kdc.conf.d.
      #
      # Please be aware though, that the last item in the includedir list below will
      # be authoritative for any given option.

      includedir /var/kerberos/krb5kdc/kdc.conf.d
      includedir /var/kerberos/krb5kdc/kdc.conf.simp.d
    KDC_CONF
  end

  let(:hiera_config) { File.expand_path('../fixtures/hieradata/hiera_compliance_engine.yaml', __dir__) }

  on_supported_os.each do |os, os_facts|
    context "on #{os}" do
      let(:facts) { os_facts }
      let(:domain) { facts[:networking][:domain] }
      let(:kdc_d) { '/var/kerberos/krb5kdc/kdc.conf.simp.d' }
      let(:selinux) { !os_facts.dig(:os, :selinux, :current_mode).nil? && os_facts.dig(:os, :selinux, :current_mode) != 'disabled' }

      context 'with simp:defaults enforced' do
        let(:hieradata) { 'simp_defaults_enforced' }

        it { is_expected.to compile.with_all_deps }
        it { is_expected.to contain_package('krb5-server') }
        it { is_expected.not_to contain_class('haveged') }

        it { is_expected.to create_krb5__kdc__realm(domain).with_initialize(true) }
        it { is_expected.to create_krb5__setting__realm(domain).with_admin_server(facts[:networking][:fqdn]) }
        it { is_expected.to create_krb5kdc_auto_keytabs('__default__').with(realms: domain, purge: true, introspect: true) }

        it { is_expected.to create_file(kdc_d).with_purge(true).with_recurse(true) }
        it { is_expected.to create_file('/var/kerberos/krb5kdc/.princ_db_creds') }
        it { is_expected.to create_file('/var/kerberos/krb5kdc/kdc.conf.d').with_ensure('directory') }

        it {
          is_expected.to create_file('/var/kerberos/krb5kdc/kdc.conf')
            .with_content(kdc_conf_8x)
        }

        it { is_expected.not_to contain_file_line('kdc.conf includedir') }
        it { is_expected.to create_exec('initialize_principal_database').with_command('cat /var/kerberos/krb5kdc/.princ_db_creds | kdb5_util create -s -P -') }
        it { is_expected.to create_exec('add_admin_principal_puppet_auto').with_command(%r{\Akadmin.local -q 'addprinc }) }
        it { is_expected.to create_file("#{kdc_d}/kdcdefaults-kdc_ports__setting").with_content("[kdcdefaults]\n  kdc_ports = 88,750\n") }
        it { is_expected.to create_file("#{kdc_d}/kdcdefaults-kdc_tcp_ports__setting").with_content("[kdcdefaults]\n  kdc_tcp_ports = 88,750\n") }
        it { is_expected.to create_krb5_acl('remove_default').with_ensure('absent') }
        it { is_expected.to create_service('krb5kdc').with_ensure('running').with_enable(true) }
        it { is_expected.to create_service('kadmin').with_ensure('running').with_enable(true) }

        it 'creates SHA-2 keys as well as SHA-1 keys for the realm' do
          is_expected.to create_file("#{kdc_d}/#{domain.tr('.', '-')}__realm").with_content(
            %r{supported_enctypes = aes256-cts-hmac-sha384-192:normal,aes128-cts-hmac-sha256-128:normal,aes256-cts-hmac-sha1-96:normal,aes128-cts-hmac-sha1-96:normal},
          )
        end

        it 'applies the SELinux hotfix where SELinux is enabled' do
          if selinux
            is_expected.to create_vox_selinux__module('krb5kdc_hotfix')
          else
            is_expected.not_to contain_vox_selinux__module('krb5kdc_hotfix')
          end
        end

        # simp_options::firewall is unset here, so the simp_options module
        # data (false) applies.
        it { is_expected.not_to contain_class('krb5::kdc::firewall') }
      end

      context 'with simp:defaults enforced and site overrides' do
        let(:hieradata) { 'simp_defaults_with_override' }

        it { is_expected.to compile.with_all_deps }
        it { is_expected.to create_file(kdc_d).without_purge }
        it { is_expected.to create_service('krb5kdc').with_ensure('running') }
      end

      context 'with simp:defaults enforced and simp_options::firewall: true' do
        let(:hieradata) { 'simp_defaults_firewall' }

        it { is_expected.to compile.with_all_deps }
        it { is_expected.to contain_class('krb5::kdc::firewall') }
        it { is_expected.to create_iptables__listen__udp('allow_kdc').with_dports([88, 750]) }
        it { is_expected.to create_iptables__listen__tcp_stateful('allow_kdc').with_dports([88, 750]) }
      end

      context 'with simp:defaults enforced, simp_options::firewall: true and krb5::firewall: false' do
        let(:hieradata) { 'simp_defaults_firewall_override' }

        it { is_expected.to compile.with_all_deps }
        it { is_expected.not_to contain_class('krb5::kdc::firewall') }
      end
    end
  end
end

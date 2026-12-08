# frozen_string_literal: true

require 'spec_helper'

shared_examples_for 'common realm config' do
  let(:realm_resource_name) { %(/var/kerberos/krb5kdc/kdc.conf.simp.d/#{title}__realm) }

  it { is_expected.to compile.with_all_deps }
  it { is_expected.to create_file(realm_resource_name) }

  it {
    file_content = catalogue.resource(%(File[#{realm_resource_name}]))[:content].dup.split("\n")
    expect(file_content).not_to be_empty
    # First line
    expect(file_content.shift).to match(%r{^\s*\[.+\]\s*})
    # Second line
    expect(file_content.shift).to match(%r{^\s+#{title.upcase}\s+=\s+\{})
    # Last line
    expect(file_content.pop).to match(%r{^\s+\}})
    # Everything else should be string key/value pairs
    file_content.each do |line|
      expect(line).to match(%r{^\s+.+\s*=\s*.+$})
      expect(line).not_to match(%r{\[.*\]})
    end
  }
end

describe 'krb5::kdc::realm' do
  context 'with supported operating systems' do
    on_supported_os.each do |os, os_facts|
      context "on #{os}" do
        let(:facts) { os_facts }

        let(:pre_condition) { 'include krb5::kdc' }
        let(:title) { 'krbtestrealm' }

        context 'with catalysts disabled and initialize = false' do
          let(:hieradata) { 'no_auto_initialize' }

          it_behaves_like 'common realm config'
          it { is_expected.not_to create_iptables__listen__tcp_stateful('krbtestrealm_allow_kdc') }
          it { is_expected.not_to create_iptables__listen__udp('krbtestrealm_allow_kdc') }
          it { is_expected.not_to create_krb5_acl('krbtestrealm_puppet_auto_admin') }

          it {
            pending('Test was marked pending when Amazon Linux 2 support was added')
            it { is_expected.not_to create_exec('add_admin_principal_puppet_auto') }
          }

          it {
            pending('Test was marked pending when Amazon Linux 2 support was added')
            it { is_expected.not_to create_exec('create_admin_principal_puppet_auto_keytab') }
          }
        end

        context 'with default parameters' do
          let(:realm_resource_name) { %(/var/kerberos/krb5kdc/kdc.conf.simp.d/#{title}__realm) }

          it_behaves_like 'common realm config'

          it 'creates SHA-2 keys first, then SHA-1 keys' do
            is_expected.to create_file(realm_resource_name).with_content(
              %r{^    supported_enctypes = aes256-cts-hmac-sha384-192:normal,aes128-cts-hmac-sha256-128:normal,aes256-cts-hmac-sha1-96:normal,aes128-cts-hmac-sha1-96:normal$},
            )
          end

          it { is_expected.to contain_class('krb5::kdc::include_config_dir') }
          it { is_expected.to create_file_line('kdc.conf includedir') }
        end

        context 'with ensure => absent' do
          let(:hieradata) { 'firewall' }
          let(:params) { { ensure: 'absent', initialize: true, kdc_ports: [88] } }

          it { is_expected.to compile.with_all_deps }
          it { is_expected.to create_file(%(/var/kerberos/krb5kdc/kdc.conf.simp.d/#{title}__realm)).with_ensure('absent') }

          it 'declares nothing else for the realm' do
            is_expected.not_to contain_file("/var/kerberos/krb5kdc/kadm5_#{title}.acl")
            is_expected.not_to contain_class('krb5::kdc::include_config_dir')
            is_expected.not_to contain_iptables__listen__udp("#{title}_allow_kdc")
            is_expected.not_to contain_krb5_acl("#{title}_puppet_auto_admin")
            is_expected.not_to contain_exec('add_admin_principal_puppet_auto')
            is_expected.not_to contain_exec('create_admin_principal_puppet_auto_keytab')
          end
        end

        context 'with default_principal_flags' do
          let(:params) { { default_principal_flags: ['preauth', '-forwardable', '+renewable'] } }

          it { is_expected.to compile.with_all_deps }
          it { is_expected.to create_file(%(/var/kerberos/krb5kdc/kdc.conf.simp.d/#{title}__realm)).with_content(%r{default_principal_flags = \+preauth,-forwardable,\+renewable}) }
        end

        context 'with an invalid default_principal_flags entry' do
          let(:params) { { default_principal_flags: ['bogus'] } }

          it { is_expected.to compile.and_raise_error(%r{'bogus' is not a valid default_principal_flags entry}) }
        end

        context 'with initialize = true' do
          let(:params) { { initialize: true } }

          it { is_expected.to compile.with_all_deps }
          it { is_expected.to create_exec('add_admin_principal_puppet_auto').with_provider('shell') }
          it { is_expected.to create_exec('create_admin_principal_puppet_auto_keytab').with_provider('shell') }

          # krb5.conf has no default_realm, so kadmin.local is told the realm
          it { is_expected.to create_exec('add_admin_principal_puppet_auto').with_command(%r{\Akadmin.local -r KRBTESTREALM -q }) }
          it { is_expected.to create_exec('add_admin_principal_puppet_auto').with_unless(%r{\Akadmin.local -r KRBTESTREALM -q }) }
          it { is_expected.to create_exec('create_admin_principal_puppet_auto_keytab').with_command(%r{\Akadmin.local -r KRBTESTREALM -q }) }
        end

        context 'with initialize = true and krb5::config::default_realm set' do
          let(:hieradata) { 'krb5_default_realm' }
          let(:params) { { initialize: true } }

          it { is_expected.to create_exec('add_admin_principal_puppet_auto').with_command(%r{\Akadmin.local -q }) }
          it { is_expected.to create_exec('create_admin_principal_puppet_auto_keytab').with_command(%r{\Akadmin.local -q }) }
        end

        context 'with firewall = true and initialize = true' do
          let(:hieradata) { 'firewall' }
          let(:params) { { initialize: true, auto_principal: 'auto_principal_bob' } }

          it_behaves_like 'common realm config'
          context 'with tcp ports' do
            let(:params) { { kdc_tcp_ports: [2000, 1234] } }

            it {
              is_expected.to create_iptables__listen__tcp_stateful(%(#{title}_allow_kdc)).with(
                {
                  order: 11,
                  trusted_nets: ['1.2.3.4/32'],
                  dports: params[:kdc_tcp_ports],
                },
              )
            }
          end

          context 'with udp ports' do
            let(:params) { { kdc_ports: [2000, 1234] } }

            it {
              is_expected.to create_iptables__listen__udp(%(#{title}_allow_kdc)).with(
                {
                  order: 11,
                  trusted_nets: ['1.2.3.4/32'],
                  dports: params[:kdc_ports],
                },
              )
            }
          end

          it { is_expected.to create_krb5_acl('krbtestrealm_puppet_auto_admin') }
          it { is_expected.to create_exec('add_admin_principal_auto_principal_bob') }
          it { is_expected.to create_exec('create_admin_principal_auto_principal_bob_keytab') }
        end
      end
    end
  end
end

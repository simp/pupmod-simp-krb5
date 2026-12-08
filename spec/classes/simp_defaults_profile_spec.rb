# frozen_string_literal: true

require 'spec_helper'
require 'yaml'

# Tests the `simp:defaults` compliance profile end to end: with
# `compliance_engine::enforcement: [simp:defaults]` in Hiera, a bare
# `include krb5` must reproduce what the module managed by default before
# 9.0.0, except for haveged and the SHA-1-only enctypes. The KDC side is in
# kdc_simp_defaults_profile_spec.rb.
#
# The "bare include declares nothing" regression specs live in init_spec.rb and
# kdc_spec.rb and guard the safe default when the profile is NOT enforced.
describe 'krb5' do
  # The pre-9.0.0 header, with its precedence note corrected (first value wins)
  let(:krb5_conf_header) do
    <<~HEADER
      # This file managed by Puppet
      # Any changes made will be reverted at the next run
      # If you wish to `enhance` the Puppet managed settings, add your settings to
      # /etc/krb5.conf.d.
      #
      # Please be aware though, that the first item in the includedir list below
      # will be authoritative for any given option.

    HEADER
  end

  let(:hiera_config) { File.expand_path('../fixtures/hieradata/hiera_compliance_engine.yaml', __dir__) }

  context 'profile data' do
    let(:profile_dir) { File.expand_path('../../SIMP/compliance_profiles', __dir__) }
    let(:checks) { YAML.safe_load_file(File.join(profile_dir, 'checks.yaml'))['checks'] }
    let(:profile) { YAML.safe_load_file(File.join(profile_dir, 'profile-simp_defaults.yaml'))['profiles']['simp:defaults'] }

    it 'lists every check, and only those checks' do
      expect(profile['checks'].keys).to match_array(checks.keys)
      expect(profile['checks'].values.uniq).to eq([true])
    end

    it 'uses puppet-class-parameter checks named after their parameter' do
      checks.each do |id, check|
        expect(check['type']).to eq('puppet-class-parameter')
        expect(id).to eq("simp:defaults.#{check['settings']['parameter'].tr(':', '.').squeeze('.')}")
      end
    end

    it 'does not restore haveged or the SHA-1-only enctypes' do
      parameters = checks.values.map { |c| c['settings']['parameter'] }
      expect(parameters.grep(%r{haveged|enctypes})).to be_empty
    end
  end

  on_supported_os.each do |os, os_facts|
    context "on #{os}" do
      let(:facts) { os_facts }
      let(:domain) { facts[:networking][:domain] }
      let(:simp_d) { '/etc/krb5.conf.simp.d' }

      context 'with simp:defaults enforced' do
        let(:hieradata) { 'simp_defaults_enforced' }

        it { is_expected.to compile.with_all_deps }
        it { is_expected.to create_package('krb5-workstation') }
        it { is_expected.not_to contain_class('haveged') }

        it { is_expected.to create_file('/etc/krb5.conf.d').with_ensure('directory') }
        it { is_expected.to create_file(simp_d).with_ensure('directory').with_purge(true).with_recurse(true) }

        it {
          is_expected.to create_file('/etc/krb5.conf')
            .with_content("#{krb5_conf_header}includedir /etc/krb5.conf.d\nincludedir #{simp_d}\n")
        }

        {
          'default_realm' => :upcased_domain,
          'dns_lookup_realm' => 'false',
          'dns_lookup_kdc' => 'true',
          'renew_lifetime' => '7d',
          'forwardable' => 'true',
          'clockskew' => '500',
        }.each do |key, value|
          it "writes #{key} under its pre-9.0.0 file name" do
            expected = (value == :upcased_domain) ? domain.upcase : value
            is_expected.to create_file("#{simp_d}/libdefaults-#{key}__setting")
              .with_content("[libdefaults]\n  #{key} = #{expected}\n")
          end
        end

        it 'maps the domain and its subdomains to the default realm' do
          is_expected.to create_file("#{simp_d}/domain_realm--#{domain.tr('.', '-')}__setting")
            .with_content("[domain_realm]\n  .#{domain} = #{domain.upcase}\n")
          is_expected.to create_file("#{simp_d}/domain_realm-#{domain.tr('.', '-')}__setting")
            .with_content("[domain_realm]\n  #{domain} = #{domain.upcase}\n")
        end

        it 'leaves the enctypes to the system crypto policy' do
          expect(catalogue.resources.map(&:title).grep(%r{enctypes})).to be_empty
        end

        it { is_expected.to create_file('/etc/krb5.conf.d/zz_simp_includedir').with_ensure('absent') }
        it { is_expected.not_to contain_class('krb5::kdc') }
      end

      context 'with simp:defaults enforced and site overrides' do
        let(:hieradata) { 'simp_defaults_with_override' }

        it { is_expected.to compile.with_all_deps }
        it { is_expected.to create_file(simp_d).without_purge }
        it { is_expected.to create_file("#{simp_d}/libdefaults-clockskew__setting").with_content("[libdefaults]\n  clockskew = 300\n") }
        it { is_expected.to create_file('/etc/krb5.conf') }
      end
    end
  end
end

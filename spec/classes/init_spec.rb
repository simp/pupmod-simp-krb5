# frozen_string_literal: true

require 'spec_helper'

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

  on_supported_os.each do |os, os_facts|
    context "on #{os}" do
      let(:facts) { os_facts }

      # Regression guard for the safe default: a bare include installs the
      # packages and declares nothing else.
      context 'with default parameters' do
        it { is_expected.to compile.with_all_deps }
        it { is_expected.to create_class('krb5::install').that_comes_before('Class[krb5::config]') }
        it { is_expected.to create_class('krb5::config') }
        it { is_expected.to create_package('krb5-workstation') }

        it 'declares no files, settings or services' do
          expect(catalogue.resources.map(&:type).uniq).not_to include('File', 'File_line', 'Service', 'Krb5::Setting', 'Krb5::Setting::Domain_realm')
        end

        it { is_expected.not_to contain_class('rngd') }
        it { is_expected.not_to contain_class('haveged') }
      end

      context 'with rngd => true' do
        let(:params) { { rngd: true } }

        it { is_expected.to compile.with_all_deps }
        it { is_expected.to contain_class('rngd') }
        it { is_expected.to contain_package('rng-tools') }
        it { is_expected.not_to contain_service('rngd') }
      end

      context 'with one setting enforced alone' do
        let(:hieradata) { 'krb5_single_setting' }

        it { is_expected.to compile.with_all_deps }

        it 'writes only that setting, as a drop-in that sorts before the crypto policy' do
          is_expected.to create_file('/etc/krb5.conf.d/00_simp_libdefaults-clockskew__setting')
            .with_ensure('present')
            .with_content("[libdefaults]\n  clockskew = 300\n")
          expect(catalogue.resources.select { |r| r.type == 'Krb5::Setting' }.map(&:title)).to eq(['libdefaults:clockskew'])
        end

        it { is_expected.not_to contain_file('/etc/krb5.conf') }
        it { is_expected.not_to contain_file('/etc/krb5.conf.d') }
      end

      context 'with every setting set' do
        let(:hieradata) { 'krb5_all_settings' }

        it { is_expected.to compile.with_all_deps }

        {
          'default_realm' => 'EXAMPLE.TEST',
          'dns_lookup_realm' => 'false',
          'dns_lookup_kdc' => 'true',
          'renew_lifetime' => '7d',
          'forwardable' => 'true',
          'clockskew' => '500',
          'permitted_enctypes' => 'aes256-cts-hmac-sha384-192,aes128-cts-hmac-sha256-128',
          'permitted_tgs_enctypes' => 'aes256-cts-hmac-sha384-192,aes128-cts-hmac-sha256-128',
          'permitted_tkt_enctypes' => 'aes256-cts-hmac-sha384-192',
        }.each do |key, value|
          it {
            is_expected.to create_file("/etc/krb5.conf.d/00_simp_libdefaults-#{key}__setting")
              .with_content("[libdefaults]\n  #{key} = #{value}\n")
          }
        end

        it 'maps each domain_realm entry, defaulting to default_realm' do
          is_expected.to create_file('/etc/krb5.conf.d/00_simp_domain_realm--example-test__setting')
            .with_content("[domain_realm]\n  .example.test = EXAMPLE.TEST\n")
          is_expected.to create_file('/etc/krb5.conf.d/00_simp_domain_realm-other-test__setting')
            .with_content("[domain_realm]\n  other.test = OTHER.TEST\n")
          is_expected.to create_file('/etc/krb5.conf.d/00_simp_domain_realm-gone-test__setting').with_ensure('absent')
        end
      end

      context "with settings set to 'absent'" do
        let(:hieradata) { 'krb5_absent_settings' }

        it { is_expected.to compile.with_all_deps }

        ['default_realm', 'dns_lookup_kdc', 'clockskew', 'renew_lifetime', 'permitted_enctypes', 'permitted_tgs_enctypes', 'permitted_tkt_enctypes'].each do |key|
          it { is_expected.to create_file("/etc/krb5.conf.d/00_simp_libdefaults-#{key}__setting").with_ensure('absent') }
        end
      end

      context 'with enctypes set' do
        let(:params) { { enctypes: ['aes256-cts-hmac-sha384-192'] } }

        it { is_expected.to compile.with_all_deps }

        ['permitted_enctypes', 'permitted_tgs_enctypes', 'permitted_tkt_enctypes'].each do |key|
          it {
            is_expected.to create_file("/etc/krb5.conf.d/00_simp_libdefaults-#{key}__setting")
              .with_content("[libdefaults]\n  #{key} = aes256-cts-hmac-sha384-192\n")
          }
        end
      end

      context 'with an invalid renew_lifetime' do
        let(:hieradata) { 'krb5_bad_renew_lifetime' }

        it { is_expected.to compile.and_raise_error(%r{not a valid krb5 time duration}) }
      end

      context 'with a domain_realm entry and no realm to map it to' do
        let(:hieradata) { 'krb5_domain_without_realm' }

        it { is_expected.to compile.and_raise_error(%r{has no 'realm', and krb5::config::default_realm is not set}) }
      end

      context 'with the deprecated realm_domains' do
        let(:hieradata) { 'krb5_realm_domains' }

        it { is_expected.to compile.with_all_deps }
        it { is_expected.to create_krb5__setting__domain_realm('legacy.test').with_realm('EXAMPLE.TEST') }
        it { is_expected.to create_krb5__setting__domain_realm('removed.test').with_ensure('absent') }
        # The Array entry wins over the Hash entry for the same domain
        it { is_expected.to create_krb5__setting__domain_realm('both.test').with_realm('EXAMPLE.TEST').with_ensure('present') }
      end

      context 'with a custom config_dir' do
        let(:hieradata) { 'krb5_custom_config_dir' }

        it { is_expected.to compile.with_all_deps }
        it { is_expected.to create_file('/etc/krb5.conf.simp.d').with_ensure('directory').without_purge }

        it 'has the packaged krb5.conf read it after the other drop-ins' do
          is_expected.to create_file('/etc/krb5.conf.d/zz_simp_includedir').with_content("includedir /etc/krb5.conf.simp.d\n")
        end

        # MIT Kerberos fails to load a profile that includes a missing directory
        it { is_expected.to create_file('/etc/krb5.conf.d/zz_simp_includedir').that_requires('File[/etc/krb5.conf.simp.d]') }

        it { is_expected.to create_file('/etc/krb5.conf.simp.d/libdefaults-clockskew__setting') }
        it { is_expected.not_to contain_file('/etc/krb5.conf') }
      end

      context 'with replace_krb5_conf and purge_config_dir' do
        let(:hieradata) { 'krb5_replace_and_purge' }

        it { is_expected.to compile.with_all_deps }
        it { is_expected.to create_file('/etc/krb5.conf.d').with_ensure('directory') }
        it { is_expected.to create_file('/etc/krb5.conf.simp.d').with_purge(true).with_recurse(true) }
        it { is_expected.to create_file('/etc/krb5.conf.d/zz_simp_includedir').with_ensure('absent') }
        it { is_expected.to create_file('/etc/krb5.conf').that_requires(['File[/etc/krb5.conf.d]', 'File[/etc/krb5.conf.simp.d]']) }

        it {
          is_expected.to create_file('/etc/krb5.conf')
            .with_content("#{krb5_conf_header}includedir /etc/krb5.conf.d\nincludedir /etc/krb5.conf.simp.d\n")
        }
      end

      context 'with replace_krb5_conf and the default config_dir' do
        let(:hieradata) { 'krb5_replace_only' }

        it { is_expected.to compile.with_all_deps }
        it { is_expected.to create_file('/etc/krb5.conf').with_content("#{krb5_conf_header}includedir /etc/krb5.conf.d\n") }
      end

      context 'with purge_config_dir and the default config_dir' do
        let(:hieradata) { 'krb5_purge_package_dir' }

        it { is_expected.to compile.and_raise_error(%r{purge_config_dir cannot be used when config_dir is '/etc/krb5.conf.d'}) }
      end
    end
  end
end

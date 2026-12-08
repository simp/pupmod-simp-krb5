# frozen_string_literal: true

require 'spec_helper'

describe 'krb5::setting' do
  context 'with supported operating systems' do
    on_supported_os.each do |os, os_facts|
      context "on #{os}" do
        let(:facts) { os_facts }

        let(:pre_condition) { 'include ::krb5' }

        let(:title) { 'libdefaults:test_option' }

        let(:params) { { value: 'bar' } }

        it {
          is_expected.to create_file(
            '/etc/krb5.conf.d/00_simp_libdefaults-test_option__setting',
          ).with_content(
            %r{\[libdefaults\]\n  test_option = bar},
          )
        }

        context 'with a target other than /etc/krb5.conf.d' do
          let(:params) { { value: 'bar', target: '/etc/krb5.conf.simp.d' } }

          it { is_expected.to create_file('/etc/krb5.conf.simp.d/libdefaults-test_option__setting') }
        end

        context 'with ensure => absent' do
          let(:params) { { value: 'bar', ensure: 'absent' } }

          it { is_expected.to create_file('/etc/krb5.conf.d/00_simp_libdefaults-test_option__setting').with_ensure('absent') }
        end
      end
    end
  end
end

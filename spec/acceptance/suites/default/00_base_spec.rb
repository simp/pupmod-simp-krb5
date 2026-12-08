# frozen_string_literal: true

require 'spec_helper_acceptance'

test_name 'krb5 class'

describe 'krb5 class' do
  include Krb5TestUtil

  hosts.each do |host|
    # The Sicura console previews the module with `puppet apply --noop` before
    # anything is installed. Preview the full `simp:defaults` KDC, not a bare
    # include: a bare include only declares packages, so it could not fail.
    context 'in noop mode from a clean state, with simp:defaults enforced' do
      # Setup, not an assertion: as before(:context) a failure errors this
      # context rather than aborting the whole suite under .rspec's --fail-fast.
      before(:context) do
        on(host, 'puppet resource package krb5-server ensure=absent')
        on(host, 'puppet resource package krb5-workstation ensure=absent')
      end

      it 'previews without errors, and reports the changes it would make' do
        with_simp_defaults_enforced(host) do
          result = apply_manifest_on(host, 'include krb5::kdc', catch_failures: true, noop: true)

          expect(result.output).to match(%r{Package\[krb5-server\]/ensure: .*\(noop\)})
          expect(result.output).to match(%r{File\[/etc/krb5.conf\]/content: .*\(noop\)})
          expect(result.output).to match(%r{Exec\[initialize_principal_database\]/returns: .*\(noop\)})
          expect(result.output).to match(%r{Service\[krb5kdc\]/ensure: .*\(noop\)})
        end
      end
    end

    context 'with a bare include' do
      let(:manifest) { %(include 'krb5') }

      # Record the packaged state before krb5 is ever applied
      before(:context) do
        on(host, 'puppet resource package krb5-workstation ensure=installed')
        on(host, 'sha256sum /etc/krb5.conf > /root/krb5.conf.sha256 && ls -A /etc/krb5.conf.d > /root/krb5.conf.d.packaged')
      end

      it 'works with no errors' do
        apply_manifest_on(host, manifest, catch_failures: true)
      end

      it 'is idempotent' do
        apply_manifest_on(host, manifest, catch_changes: true)
      end

      it 'leaves /etc/krb5.conf and /etc/krb5.conf.d alone' do
        apply_manifest_on(host, manifest, catch_failures: true)

        on(host, 'sha256sum --check --status /root/krb5.conf.sha256')
        on(host, 'test "$(ls -A /etc/krb5.conf.d)" = "$(cat /root/krb5.conf.d.packaged)"')
      end
    end

    # A single setting, enforced alone with no profile and no purge, must take
    # effect; un-enforcing it later must leave it in place; `absent` removes it.
    context 'with one setting enforced on its own' do
      let(:manifest) { %(include 'krb5') }
      let(:dropin) { '/etc/krb5.conf.d/00_simp_libdefaults-default_realm__setting' }

      it 'takes effect when set' do
        set_hieradata_on(host, { 'krb5::config::default_realm' => 'one.test' })
        apply_manifest_on(host, manifest, catch_failures: true)
        apply_manifest_on(host, manifest, catch_changes: true)

        expect(client_default_realm(host)).to eq('ONE.TEST')
      end

      it 'stays in effect when no longer set' do
        set_hieradata_on(host, {})
        apply_manifest_on(host, manifest, catch_failures: true)

        on(host, "test -f #{dropin}")
        expect(client_default_realm(host)).to eq('ONE.TEST')
      end

      it "is removed when set to 'absent'" do
        set_hieradata_on(host, { 'krb5::config::default_realm' => 'absent' })
        apply_manifest_on(host, manifest, catch_failures: true)

        on(host, "test ! -e #{dropin}")
        expect(client_default_realm(host)).not_to eq('ONE.TEST')
      end
    end

    # A config_dir other than /etc/krb5.conf.d is included by a drop-in, so it
    # still takes effect without replacing /etc/krb5.conf.
    context 'with a custom config_dir' do
      let(:manifest) { %(include 'krb5') }

      after(:context) do
        on(host, 'rm -rf /etc/krb5.conf.d/zz_simp_includedir /etc/krb5.conf.simp.d')
      end

      it 'takes effect without replacing /etc/krb5.conf' do
        set_hieradata_on(host, { 'krb5::config::config_dir' => '/etc/krb5.conf.simp.d', 'krb5::config::default_realm' => 'two.test' })
        apply_manifest_on(host, manifest, catch_failures: true)
        apply_manifest_on(host, manifest, catch_changes: true)

        on(host, 'test -f /etc/krb5.conf.d/zz_simp_includedir')
        on(host, 'sha256sum --check --status /root/krb5.conf.sha256')
        expect(client_default_realm(host)).to eq('TWO.TEST')
      end
    end

    context 'when acting as a KDC with simp:defaults enforced' do
      let(:manifest) { %(include 'krb5::kdc') }
      let(:realm) { fact_on(host, 'networking.domain').upcase }

      it 'works with no errors' do
        with_simp_defaults_enforced(host) do
          apply_manifest_on(host, manifest, catch_failures: true)
        end
      end

      it 'is idempotent' do
        with_simp_defaults_enforced(host) do
          apply_manifest_on(host, manifest, catch_changes: true)
        end
      end

      ['krb5kdc', 'kadmin'].each do |svc|
        it "is running service #{svc}" do
          result = on(host, "puppet resource service #{svc}")
          expect(result.stdout).to match(%r{ensure\s*=> 'running'})
          expect(result.stdout).to match(%r{enable\s*=> '?true'?})
        end
      end

      it 'manages /etc/krb5.conf as before 9.0.0' do
        result = on(host, 'cat /etc/krb5.conf')
        expect(result.stdout).to include('This file managed by Puppet')
        expect(result.stdout).to include('includedir /etc/krb5.conf.simp.d')
      end

      it 'sets up a default realm' do
        domain = fact_on(host, 'networking.domain')
        result = on(host, "cat /etc/krb5.conf.simp.d/domain_realm-#{domain.tr('.', '-')}__setting")
        expect(result.stdout).to match(%r{\[domain_realm\]\n\s+#{domain} = #{domain.upcase}}m)
      end

      it 'manages /var/kerberos/krb5kdc/kdc.conf' do
        result = on(host, 'cat /var/kerberos/krb5kdc/kdc.conf')
        expect(result.stdout).to include('This file managed by Puppet')
      end

      it 'listens on the configured KDC ports' do
        result = on(host, 'cat /var/kerberos/krb5kdc/kdc.conf.simp.d/kdcdefaults-kdc_ports__setting')
        expect(result.stdout).to match(%r{\[kdcdefaults\]\n\s+kdc_ports = 88,750}m)
      end

      # simp/pupmod-simp-krb5#150: the EL9 and EL10 FIPS crypto policy only
      # permits the SHA-2 enctypes, so the realm must have SHA-2 keys.
      it 'creates SHA-2 keys for the realm' do
        result = on(host, "kadmin.local -q 'getprinc krbtgt/#{realm}@#{realm}'")
        expect(result.stdout).to match(%r{Key: vno \d+, aes256-cts-hmac-sha384-192})
        expect(result.stdout).to match(%r{Key: vno \d+, aes128-cts-hmac-sha256-128})
      end
    end

    context 'when acting as a client' do
      it 'does not have any initial tickets' do
        on(host, 'klist', acceptable_exit_codes: [1])
      end

      it 'is able to get a ticket' do
        default_principal = on(host, 'cat /var/kerberos/krb5kdc/*.acl | tail -1').stdout.strip.split(%r{\s+}).first
        keytab = on(host, 'ls /var/kerberos/krb5kdc/*.keytab | tail -1').stdout.strip

        on(host, "kinit -k -t #{keytab} #{default_principal}")
      end

      it 'has tickets after initialization' do
        on(host, 'klist')
      end
    end
  end
end

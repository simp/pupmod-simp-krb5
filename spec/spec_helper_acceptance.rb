# frozen_string_literal: true

require 'beaker-rspec'
require 'tmpdir'
require 'yaml'
require 'simp/beaker_helpers'
include Simp::BeakerHelpers

# Helpers shared by the krb5 acceptance suites
module Krb5TestUtil
  # Runs the block with `compliance_engine::enforcement: [simp:defaults]` in
  # force, then puts the environment's hiera.yaml back. The Compliance Engine
  # layer goes last, so it has the lowest priority, as it does at a real site.
  # `extra_hieradata` is merged into the hieradata written for the block.
  def with_simp_defaults_enforced(host, extra_hieradata = {})
    original = get_hiera_config_on(host)
    config = YAML.safe_load(original)
    config['hierarchy'] << {
      'name'       => 'Compliance Engine',
      'lookup_key' => 'compliance_engine::enforcement',
    }
    set_hiera_config_on(host, config)
    set_hieradata_on(host, { 'compliance_engine::enforcement' => ['simp:defaults'] }.merge(extra_hieradata))

    yield
  ensure
    set_hiera_config_on(host, original) if original
  end

  # The default realm the Kerberos client library uses, as kinit reports it
  def client_default_realm(host)
    result = on(host, 'KRB5CCNAME=FILE:/tmp/krb5_acceptance_cc KRB5_TRACE=/dev/stderr timeout 10 kinit nobody </dev/null 2>&1', accept_all_exit_codes: true)
    result.stdout[%r{nobody@([A-Za-z0-9.-]+)}, 1]
  end
end

unless ENV['BEAKER_provision'] == 'no'
  hosts.each do |host|
    # Install Puppet
    if host.is_pe?
      install_pe
    else
      install_puppet
    end
  end
end

RSpec.configure do |c|
  # ensure that environment OS is ready on each host
  fix_errata_on hosts

  # Detect cases in which no examples are executed (e.g., nodeset does not
  # have hosts with required roles)
  c.fail_if_no_examples = true

  # Readable test descriptions
  c.formatter = :documentation

  # Configure all nodes in nodeset
  c.before :suite do
    # Install modules and dependencies from spec/fixtures/modules
    copy_fixture_modules_to(hosts)
    begin
      server = only_host_with_role(hosts, 'server')
    rescue ArgumentError => e
      server = only_host_with_role(hosts, 'default')
    end

    # Generate and install PKI certificates on each SUT
    Dir.mktmpdir do |cert_dir|
      run_fake_pki_ca_on(server, hosts, cert_dir)
      hosts.each { |sut| copy_pki_to(sut, cert_dir, '/etc/pki/simp-testing') }
    end

    # add PKI keys
    copy_keydist_to(server)
  rescue StandardError, ScriptError => e
    raise e unless ENV['PRY']

    # rubocop:disable Lint/Debugger
    require 'pry'
    binding.pry
    # rubocop:enable Lint/Debugger
  end
end

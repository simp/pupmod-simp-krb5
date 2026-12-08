[![License](https://img.shields.io/:license-apache-blue.svg)](http://www.apache.org/licenses/LICENSE-2.0.html)
[![CII Best Practices](https://bestpractices.coreinfrastructure.org/projects/73/badge)](https://bestpractices.coreinfrastructure.org/projects/73)
[![Puppet Forge](https://img.shields.io/puppetforge/v/simp/krb5.svg)](https://forge.puppetlabs.com/simp/krb5)
[![Puppet Forge Downloads](https://img.shields.io/puppetforge/dt/simp/krb5.svg)](https://forge.puppetlabs.com/simp/krb5)
[![Build Status](https://travis-ci.org/simp/pupmod-simp-krb5.svg)](https://travis-ci.org/simp/pupmod-simp-krb5)

# Krb5

#### Table of Contents

- [Krb5](#krb5)
      - [Table of Contents](#table-of-contents)
  - [Breaking changes in 9.0.0](#breaking-changes-in-900)
    - [Path 1: set the parameters you need](#path-1-set-the-parameters-you-need)
    - [Path 2: enforce the `simp:defaults` profile](#path-2-enforce-the-simpdefaults-profile)
    - [Upgrading an existing KDC](#upgrading-an-existing-kdc)
  - [Module Description](#module-description)
  - [Setup](#setup)
    - [What krb5 affects](#what-krb5-affects)
    - [Setup Requirements](#setup-requirements)
    - [Beginning with krb5](#beginning-with-krb5)
    - [Entropy](#entropy)
    - [Where settings are written](#where-settings-are-written)
  - [Usage](#usage)
    - [Automatically manage the KDC and keytabs on clients](#automatically-manage-the-kdc-and-keytabs-on-clients)
    - [Keytab Propagation](#keytab-propagation)
    - [Manual Configuration and Expansion](#manual-configuration-and-expansion)
      - [Creating Admin Principals](#creating-admin-principals)
        - [ACL Configuration](#acl-configuration)
        - [Create Your Admin Principal](#create-your-admin-principal)
        - [Creating Host Principals](#creating-host-principals)
      - [Create Your Keytabs](#create-your-keytabs)
    - [Integration with SIMP NFS Module](#integration-with-simp-nfs-module)
  - [Limitations](#limitations)
  - [Development](#development)
  - [Acceptance tests](#acceptance-tests)

## Breaking changes in 9.0.0

`include krb5` and `include krb5::kdc` no longer configure anything on their
own. They install the packages, and every other behavior is opt-in:

* `include krb5` no longer replaces `/etc/krb5.conf`, no longer creates or
  purges `/etc/krb5.conf.simp.d`, and writes no settings. Each
  `krb5::config` setting (`default_realm`, `dns_lookup_realm`,
  `dns_lookup_kdc`, `renew_lifetime`, `forwardable`, `clockskew`, the
  `[domain_realm]` mappings and the `permitted_*enctypes`) is unset by
  default. An unset setting is left as the OS, the package or an
  administrator configured it; a value writes it; `absent` removes it.
* `krb5::config::config_dir` defaults to `/etc/krb5.conf.d`, which the
  packaged `/etc/krb5.conf` already includes.
* `include krb5::kdc` no longer manages the `krb5kdc` and `kadmin` services,
  creates the principal database, sets up a realm, generates host keytabs,
  sets `kdc_ports`/`kdc_tcp_ports`, replaces `kdc.conf`, purges
  `kdc.conf.simp.d` or edits `kadm5.acl`.
* `krb5::firewall` defaults to `false` instead of following
  `simp_options::firewall`.
* haveged support is removed (`krb5::haveged`, `krb5::kdc::haveged`); see
  [Entropy](#entropy).
* `krb5::config::puppet_exclusive_managed`, which had no effect, is removed.
* `krb5::enctypes` no longer defaults to the SHA-1 enctypes, which the EL9
  and EL10 FIPS crypto policy does not permit. When it is unset, the system
  crypto policy decides.
* `krb5::kdc::realm::supported_enctypes` defaults to the SHA-2 enctypes
  followed by the SHA-1 ones. See
  [Upgrading an existing KDC](#upgrading-an-existing-kdc).
* `krb5::config::default_realm` and the realms in `[domain_realm]` are
  written in upper case, like every other realm name this module writes.
* `krb5::config::realm_domains` is deprecated in favor of
  `krb5::config::domain_realm_entries`.

Upgrading changes nothing on disk by itself: files the previous version
wrote are left in place. There are two ways to keep managing them.

### Path 1: set the parameters you need

Set only what your site needs. For example, a client:

```yaml
krb5::config::default_realm: example.com
krb5::config::domain_realm_entries:
  .example.com: {}
  example.com: {}
krb5::config::dns_lookup_kdc: true
```

and a KDC:

```yaml
krb5::kdc::auto_initialize: true
krb5::kdc::auto_generate_host_keytabs: true
krb5::kdc::service::ensure: running
krb5::kdc::service::enable: true
krb5::kdc::config::kdc_ports: [88, 750]
krb5::kdc::config::kdc_tcp_ports: [88, 750]
```

The destructive behaviors are separate opt-ins, all `false` by default:

* `krb5::config::replace_krb5_conf` replaces `/etc/krb5.conf`
* `krb5::config::purge_config_dir` purges `krb5::config::config_dir` (not
  allowed for `/etc/krb5.conf.d`)
* `krb5::kdc::config::replace_kdc_conf` replaces `kdc.conf`
* `krb5::kdc::config::purge_config_dir` purges `krb5::kdc::config_dir`
* `krb5::kdc::config::initialize_database` creates the principal database
  (also done by `krb5::kdc::auto_initialize`)
* `krb5::kdc::config::remove_default_acl` removes the example
  `*/admin@EXAMPLE.COM` entry from `kadm5.acl`

### Path 2: enforce the `simp:defaults` profile

The module ships a `simp:defaults` profile for the
[compliance_engine](https://github.com/simp/rubygem-simp-compliance_engine)
Hiera backend. It is a drop-in restoration of the behavior before 9.0.0,
**including the destructive parts**: `/etc/krb5.conf` and `kdc.conf` are
replaced, `/etc/krb5.conf.simp.d` and `kdc.conf.simp.d` are purged, the KDC
services are managed, and the realm, principal database and host keytabs are
set up automatically.

Add the compliance_engine layer to your environment's `hiera.yaml` and
enforce the profile:

```yaml
compliance_engine::enforcement:
  - simp:defaults
```

The profile restores everything except:

* haveged, which this version removes
* the SHA-1-only `permitted_*enctypes`. Before 9.0.0 these had no effect
  wherever `/etc/krb5.conf.d/crypto-policies` existed, because that file is
  read first; the crypto policy still decides.

`krb5::firewall` follows `simp_options::firewall` under the profile. This
needs either the `simp/simp_options` module (3.2.0 or later, which ships a
default for that key) or `simp_options::firewall` set in your Hiera;
otherwise the catalog fails with `expects a Boolean value, got String`.

Your own Hiera always takes precedence over the profile. To keep the old
behavior but drop a destructive part, enforce the profile and override that
one setting:

```yaml
compliance_engine::enforcement:
  - simp:defaults
krb5::config::purge_config_dir: false
krb5::kdc::config::purge_config_dir: false
```

### Upgrading an existing KDC

`supported_enctypes` only affects keys created after it changes. A realm
created by an earlier version has only SHA-1 keys, which the EL9 and EL10
FIPS crypto policy does not permit. To add SHA-2 keys to an existing
principal, change its keys while keeping the old ones, for example:

```shell
kadmin.local -q 'cpw -randkey -keepold krbtgt/EXAMPLE.COM@EXAMPLE.COM'
```

When the services are not managed by Puppet, configuration changes are
written but not loaded. Restart the services to apply them:

```shell
systemctl restart krb5kdc kadmin
```

## Module Description

Management of the MIT Kerberos Stack

This module is a component of the [System Integrity Management Platform](https://simp-project.com),
a compliance-management framework built on Puppet.

This module is designed for use within a larger SIMP ecosystem, but many of its
functions can be used independently.

See [REFERENCE.md](./REFERENCE.md) for full API details.

## Setup

### What krb5 affects

By default the module only installs the Kerberos packages. With the
`simp:defaults` profile (or the equivalent parameters), it sets up a fully
functional KDC in your environment and generates keytabs for one admin user,
and all of your hosts that it can discover via the SIMP ``keydist``
directory.


``keydist`` discovery only works if the KDC is on the same system as your Puppet Server!

### Setup Requirements

To use this module, simply install it into your environment's modulepath.

If you wish to have your keytabs available for automatic distribution via
puppet, you will need to create a ``krb5_files`` module that the ``puppet``
user can write to.

It is recommended that you make this a location that is separated from your
regular modules so that your code synchronization engine does not remove the
files and so that this sensitive information is not placed into revision
control.

The simplest method for doing this is to create an ``environment.conf`` file in
your environment that has something like the following:

  The ``simp`` directory in the example below should be used unless you
  explicitly set ``krb5::kdc::auto_keytabs::output_dir``.

```shell
modulepath = modules:/var/simp/environments/<my_environment>/site_files:$basemodulepath
```
You will then need to create the target keytabs directory in that space so that
the puppet type knows that it should write the keytabs.

To create the default required directories, run the following on the puppet master:

```shell
   mkdir -p /var/simp/environments/<my_environment>/site_files/krb5_files/files/keytabs
   chgrp -R puppet /var/simp
   chmod -R g+rX /var/simp
   chmod g+w /var/simp/environments/<my_environment>/site_files/krb5_files/files/keytabs
```

If you have SELinux enabled, don't forget to set your contexts appropriately!

```shell
   chcon -R -t puppet_var_lib_t /var/simp
```

### Beginning with krb5

The following sections give a brief guide on how to get started, for more
information, please see the official [Red Hat Documentation](https://access.redhat.com/knowledge/docs/en-US/Red_Hat_Enterprise_Linux/6/html/Managing_Smart_Cards/Configuring_a_Kerberos_5_Server.html).

--------------------

>  **NOTE**
>
>  You can skip this section if you're using the default settings. These will
>  complete the following for you with randomly generated passwords for all
>  keytabs and the master password.

--------------------

### Entropy

haveged support was removed in 9.0.0. To have the module include
[`simp/rngd`](https://github.com/simp/pupmod-simp-rngd), set `krb5::rngd`. By
default `rngd` only installs `rng-tools`; set `rngd::service_ensure` and
`rngd::service_enable` to run the daemon. On kernels 5.6 and later (EL9,
EL10) a userspace entropy daemon is rarely needed. On a KDC, `rngd` is
ordered before the realm initialization.

```yaml
krb5::rngd: true
rngd::service_ensure: running
rngd::service_enable: true
```

Removing haveged support does not remove haveged from nodes where it was
installed.

### Where settings are written

MIT Kerberos clients use the **first** value they read for a setting, and
read the files in an included directory in byte order. The packaged
`/etc/krb5.conf` includes `/etc/krb5.conf.d` before its own settings, and
that directory holds the system crypto policy (`crypto-policies`) and other
packages' drop-ins. Each setting in `krb5::config::config_dir` is its own
file:

* In `/etc/krb5.conf.d` (the default), the files are prefixed with
  `00_simp_`, so a setting made with this module takes precedence over the
  crypto policy, other drop-ins and `/etc/krb5.conf` itself. An
  administrator's file that sorts before `00_simp_` still wins.
* Any other `config_dir` is read after all of `/etc/krb5.conf.d`. Without
  `replace_krb5_conf`, a `/etc/krb5.conf.d/zz_simp_includedir` drop-in
  includes it; with `replace_krb5_conf`, `/etc/krb5.conf` includes
  `/etc/krb5.conf.d` and then `config_dir`. In both cases the crypto policy
  takes precedence over the `permitted_*enctypes` settings.
* If you set `config_dir` back to `/etc/krb5.conf.d` (without
  `replace_krb5_conf`), the module stops managing the old directory and its
  drop-in but leaves both in place, so the settings in it stay in effect. To
  retire it, delete `/etc/krb5.conf.d/zz_simp_includedir` before the
  directory: MIT Kerberos fails to start, in every client and daemon, when an
  `includedir` names a directory that doesn't exist.

The KDC uses the **last** value it reads, and reads `/etc/krb5.conf` (with
its includes) after `kdc.conf`. KDC settings and realms are written to
`krb5::kdc::config_dir`, which is included at the end of `kdc.conf`, so they
take precedence over the settings above that line, and over the files in
`kdc.conf.d` when `replace_kdc_conf` is set.

## Usage

### Automatically manage the KDC and keytabs on clients

The examples in this section provides the hiera configuration needed to
automatically set up the KDC along with automated keytab distribution. They
assume the `simp:defaults` profile is enforced (see
[Breaking changes in 9.0.0](#breaking-changes-in-900)).

Set the following to be applied to all nodes that require Kerberos connectivity

```yaml
   classes:
     - 'krb5::keytab'

   krb5: true
```

On your puppet server, set the following

```yaml
   classes:
     - 'krb5::kdc'
```

### Keytab Propagation

When puppet runs on the server, it will generate a set of keytabs, one per
known host. By default, the keytabs will be placed in
``/var/kerberos/krb5kdc/generated_keytabs/``. If the setup instructions were
followed for the puppet server, then the keytabs will be placed in the
created directory.

During subsequent client execution, each puppet client will have all generated
keytabs copied to their system in ``/etc/krb5_keytabs``. The default keytab,
``krb5.keytab``, will be copied to ``/etc/krb5.keytab`` and act as the system
default.

While it is unlikely that you will have more than one keytab, the facility has
been created to support that structure should you require it in the future for
different applications.

-----------------

> **NOTE**
>
>  Should you opt out of combining your puppet server and KDC, you will need to
>  copy the generated keytabs from your KDC to the puppet server and into a
>  ``keytabs`` distribution space as specified in `Setup Requirements`. Be sure
>  to properly set your permissions after copy!

-----------------

### Manual Configuration and Expansion

If you opt out of the automated process above, you can use the following to
generate keytabs for your principals and distribute them in a manner of your
choice.

#### Creating Admin Principals

##### ACL Configuration

The following Puppet code snippet will create an ACL for your admin user that
is **probably** appropriate for your organization.

```ruby

   krb5_acl{ "${facts['networking']['domain']}_admin":
     principal       => "*/admin@${facts['networking']['domain']}",
     operation_mask  => '*'
   }
```

##### Create Your Admin Principal

Your first principal will be an admin principal and will be allowed to manage
the environment since it is in the `admin` group. This **must** be created on
the KDC system.

Run the following command, as root, to create your principal:

```bash
   /usr/sbin/kadmin.local -r YOUR.DOMAIN -q "addprinc <username>/admin"
```

You can now do everything remotely using this principal. Load it using

```bash
   $ /usr/bin/kinit <username>/admin
```

##### Creating Host Principals

Before you can really do anything with your hosts, you need to ensure that the
host itself has a keytab.

It is highly recommended that you use the instructions in `Setup Requirements`
to provide a protected space for your keytabs to be distributed.

On the KDC, generate a principal for each host in your environment using the
following:

```bash
   /usr/sbin/kadmin.local -r YOUR.DOMAIN -q 'addprinc -randkey host/<fqdn>'
```

#### Create Your Keytabs

Then, create a separate keytab file for each of your created hosts using the
following command:

```bash
   /usr/sbin/kadmin.local -r YOUR.DOMAIN -q 'ktadd -k <fqdn>.keytab host/<fqdn>'
```

Once this is complete, the keys will be propagated across your environment per
`Keytab Propagation`.

### Integration with SIMP NFS Module

Please see our [NFS module documentation](https://github.com/simp/pupmod-simp-nfs) or our [online documentation](https://simp.readthedocs.io/en/stable/user_guide/HOWTO/NFS.html) for
information on how to integrate KRB5 with NFS.

## Limitations

SIMP Puppet modules are generally intended to be used on a Red Hat Enterprise Linux-compatible distribution.

## Development

Please read our [Contribution Guide](https://simp.readthedocs.io/en/stable/contributors_guide/index.html).

If you find any issues, they can be submitted to our [JIRA](https://simp-project.atlassian.net).

## Acceptance tests

To run the system tests, you need `Vagrant` installed.

You can then run the following to execute the acceptance tests:

```shell
   bundle exec rake beaker:suites
```

Some environment variables may be useful:

```shell
   BEAKER_debug=true
   BEAKER_provision=no
   BEAKER_destroy=no
   BEAKER_use_fixtures_dir_for_modules=yes
```

*  ``BEAKER_debug``: show the commands being run on the STU and their output.
*  ``BEAKER_destroy=no``: prevent the machine destruction after the tests
   finish so you can inspect the state.
*  ``BEAKER_provision=no``: prevent the machine from being recreated.  This can
   save a lot of time while you're writing the tests.
*  ``BEAKER_use_fixtures_dir_for_modules=yes``: cause all module dependencies
   to be loaded from the ``spec/fixtures/modules`` directory, based on the
   contents of ``.fixtures.yml``. The contents of this directory are usually
   populated by ``bundle exec rake spec_prep``. This can be used to run
   acceptance tests to run on isolated networks.

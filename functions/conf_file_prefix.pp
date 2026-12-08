# @summary The prefix for the name of a file this module writes to `$target`
#
# MIT Kerberos reads the files in an included directory in byte order and uses
# the first value it finds for a setting. Files written to `/etc/krb5.conf.d`,
# which also holds the system crypto policy (`crypto-policies`) and other
# packages' drop-ins, are prefixed with `00_simp_` so that they are read first.
# Files in any other directory keep their unprefixed names.
#
# @param target
#   The directory the file is written to
#
# @return [String]
#   `00_simp_` for `/etc/krb5.conf.d`, otherwise an empty String
#
function krb5::conf_file_prefix(Stdlib::Absolutepath $target) >> String {
  $target.regsubst('/+$', '') ? {
    '/etc/krb5.conf.d' => '00_simp_',
    default            => '',
  }
}

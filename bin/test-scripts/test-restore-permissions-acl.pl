#!/usr/bin/perl
## restore-permissions on acl paths : the kept mask is no change, a second ##
## pass changes nothing [ idempotent ], a real mode difference still lands ##
## runs only against a temp root [ -root \ -rules ], never the checkout    ##
use v5.32;
use strict;
use warnings;
use File::Temp qw| tempdir |;
use FindBin    qw| $RealBin |;
use Test::More;

my $tool = "$RealBin/../admin/restore-permissions";
my $user = getpwuid($<);
plan skip_all => 'setfacl \ getfacl missing'
    if
    system('command -v setfacl >/dev/null && command -v getfacl >/dev/null');

my $root = tempdir( CLEANUP => 1 );
mkdir "$root/t" or die $!;
for my $name (qw| acl plain exec |) {
    open( my $fh, '>', "$root/t/$name" ) or die $!;
    close $fh;
}
chmod 0664, "$root/t/acl", "$root/t/plain";
chmod 0664, "$root/t/exec";
plan skip_all => 'acl not supported on the temp fs'
    if system( qw| setfacl -m |, "u:$user:rwx", "$root/t/acl" );
system( qw| setfacl -m |, "u:$user:rwx", "$root/t/exec" ) == 0 or die;

sub run_tool {
    my @extra = @_;
    my $out   = qx| "$tool" -root "$root" -rules "$root/rules" @extra 2>&1 |;
    return $out;
}
sub mode { ( ( stat shift )[2] ) & 07777 }

sub mask {
    qx| getfacl -p --omit-header "$_[0]" | =~ m|^mask::(\S+)|m ? $1 : '';
}

## rules are relative to the root [ $root ] ##
open( my $rf, '>', "$root/rules" ) or die $!;
print {$rf} " RF 644 --> t\n F 755 --> t/exec\n";
close $rf;

my $out = run_tool(qw| -n |);
like( $out, qr|plain|, 'plain 0664 differs' );
unlike( $out, qr|: acl\b|, 'acl path with kept mask does not differ' );
like( $out, qr|exec|, 'real mode difference on an acl path differs' );

run_tool();
is( sprintf( '%04o', mode("$root/t/plain") ), '0644', 'plain -> 0644' );
is( mask("$root/t/acl"),                      'rwx',  'acl mask kept' );
is( sprintf( '%04o', mode("$root/t/exec") & 0707 ),
    '0705', 'exec owner \ other bits applied' );
is( mask("$root/t/exec"), 'rwx', 'exec mask kept' );

$out = run_tool(qw| -v |);
like( $out, qr|no changes|, 'second pass : no changes [ idempotent ]' );

done_testing();

#,,,,,,..,,..,.,.,,,,,,,,,,,,,.,.,,,.,,,,,,,,,..,,...,...,.,.,.,.,,.,,..,,..,,
#MZWQLM2LZZU64UHULR33T4GWDE5KZLCGA7QDRZNDWUNIYJFIDXQLYSJHHQDVVDR65COAP5QTWTCDC
#\\\|YP6BCHZLWJDQ447WUQWPPELIHW5RUBALJR3BW6ZYFPHLHB7ASNA \ / AMOS7 \ YOURUM ::
#\[7]TM724I2FNO6B7CQYUT3NQ3TTAA36BKAOHXLOO52NJCZLPTHN74DA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::

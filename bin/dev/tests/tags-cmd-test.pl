#!/usr/bin/perl
## [:< ##
## standalone tags command tests [ scratch data dir, no zenka ] ##

use v5.32;
use strict;
use warnings;
use English    qw| -no_match_vars |;
use open       qw| :encoding(UTF-8) |;
use Cwd        qw| abs_path |;
use File::Path qw| make_path |;
use File::Temp qw| tempdir |;
use FindBin    qw| $Bin |;
use constant { TRUE => 5, FALSE => 0 };    ## as bin/Protocol-7 ##

my $root = abs_path("$Bin/../../..") or die 'cannot locate protocol-7 root';
unshift @INC, "$root/data/lib-path/pm";
require AMOS7::CHKSUM;

my ( %code, %data );
my $call;
my $ntime = 2455747200000;
$code{'base.ntime'} = sub { return ++$ntime };

$code{'file.make_path'} = sub {
    my $path = shift // return 0;
    make_path($path) if not -d $path;
    return -d $path ? 1 : 0;
};
$code{'file.read'} = sub {
    my $path = shift // return undef;
    open( my $fh, '<', $path ) or return undef;
    my $content = do { local $RS = undef; <$fh> };
    close $fh;
    return $content;
};
$code{'file.write'} = sub {
    my ( $path, $content ) = @_;
    open( my $fh, '>', $path ) or return 0;
    print {$fh} $content // '';
    return close($fh) ? 1 : 0;
};

sub load_module {
    my ( $name, $source_name ) = @_;
    $source_name //= $name;
    my $path = "$root/src/$source_name";
    open( my $fh, '<', $path ) or die "cannot read $path : $OS_ERROR";
    my $src = do { local $RS = undef; <$fh> };
    close $fh;
    $src =~ s|\<\[([\w\-\.]+)\]\>\s*->\(|\$code{'$1'}->(|g;
    $src =~ s|\<\[([\w\-\.]+)\]\>|\$code{'$1'}->()|g;
    $src =~ s|\<([a-zA-Z][\w\-]*(?:\.[\w\-]+)+)\>|\$data{'$1'}|g;
    my $cref = eval "sub {\n$src\n}";
    die "compile error in $name : $EVAL_ERROR" if length $EVAL_ERROR;
    $code{$name} = $cref;
    return $cref;
}

load_module( 'format.inline-nested.encode',
    'base.format.inli' . 'ne-nested.encode' );
load_module( 'format.inline-nested.decode',
    'base.format.inli' . 'ne-nested.decode' );
load_module( 'chk-sum.amos', 'base.chk-sum.amos' );
load_module($ARG) for qw|
    tags.storage.load
    tags.storage.save
    tags.ensure
    tags.list
    tags.resolve
    tags.create
    tags.rename
    tags.descendants
    tags.add-parent
    tags.remove-parent
    tags.merge
    tags.rule.parse
    tags.rule.evaluate
    tags.rule.set
    tags.image.set
    tags.image.unset
    tags.for-image
    tags.init_code
    tags.cmd.list-tags
    tags.cmd.create
    tags.cmd.rename
    tags.cmd.add-parent
    tags.cmd.remove-parent
    tags.cmd.merge
    tags.cmd.resolve
    tags.cmd.descendants
    tags.cmd.rule-set
    tags.cmd.rule-clear
    tags.cmd.image-set
    tags.cmd.image-unset
    tags.cmd.for-image
    |;

my $scratch
    = tempdir( 'protocol-7-tags-cmd-test-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
$data{'tags.data_dir'}     = $scratch;
$data{'tags.starter_file'} = "$root/cfg/tags.starter";
$data{'system.root_path'}  = $root;
$code{'tags.init_code'}->();

my ( $pass, $fail ) = ( 0, 0 );

sub ok {
    my ( $condition, $label ) = @_;
    if ($condition) {
        $pass++;
        print "ok     - $label\n";
    } else {
        $fail++;
        print "NOT OK - $label\n";
    }
}

sub command {
    my ( $name, $args ) = @_;
    $call = { 'args' => $args // '' };
    my $reply = $code{"tags.cmd.$name"}->();
    ok( ref $reply eq 'HASH'
            && exists $reply->{'mode'}
            && exists $reply->{'data'}
            && !ref $reply->{'data'},
        "$name returns a mode and text data reply"
    );
    ok( $reply->{'data'} !~ m| ; |, "$name uses colon framing" );
    return $reply;
}

my $media = command( 'create', 'media' );
ok( $media->{'mode'} eq 'true'
        && $media->{'data'} =~ m|^created : [A-Z2-7]{7} : media|,
    'create returns the new tag as text'
);
my ($media_id) = $media->{'data'} =~ m|^created : ([A-Z2-7]{7})|;

my $photo = command( 'create', 'photo media' );
my ($photo_id) = $photo->{'data'} =~ m|^created : ([A-Z2-7]{7})|;
ok( $photo->{'mode'} eq 'true' && $photo->{'data'} =~ m|parents : $media_id|,
    'create accepts a parent'
);

my $added = command( 'add-parent', 'photo safe-for-all-audiences' );
ok( $added->{'mode'} eq 'true'
        && $added->{'data'} =~ m|parents : .*[A-Z2-7]{7},|,
    'add-parent returns all direct parents'
);
my $removed = command( 'remove-parent', 'photo safe-for-all-audiences' );
ok( $removed->{'mode'} eq 'true'
        && $removed->{'data'} =~ m|parents : $media_id|,
    'remove-parent returns the remaining parents'
);

my $descendants = command( 'descendants', 'media' );
ok( $descendants->{'mode'} eq 'size'
        && $descendants->{'data'} eq "$photo_id : photo\n",
    'descendants returns one text line per tag'
);

my $renamed = command( 'rename', 'photo photograph' );
ok( $renamed->{'mode'} eq 'true'
        && $renamed->{'data'} eq "renamed : $photo_id : photograph",
    'rename preserves the id in its reply'
);
my $resolved = command( 'resolve', 'photograph' );
ok( $resolved->{'mode'} eq 'true'
        && $resolved->{'data'} eq "resolved : photograph : $photo_id",
    'resolve returns the canonical id'
);

my $rule = command( 'rule-set', 'photograph metrics.blur < 80' );
ok( $rule->{'mode'} eq 'true'
        && $rule->{'data'}
        =~ m|rule set : $photo_id : photograph : metrics.blur < 80|,
    'rule-set preserves the rule text'
);

my $image_sum = 'A' x 77;
my $allowed   = command( 'image-set', "$image_sum photograph allow" );
ok( $allowed->{'mode'} eq 'true'
        && $allowed->{'data'} eq "image : $image_sum : "
        . "tag : $photo_id : allow",
    'image-set reports an allow decision'
);
my $with_allow = command( 'for-image', $image_sum );
ok( $with_allow->{'mode'} eq 'size'
        && $with_allow->{'data'} =~ m|$photo_id : photograph|
        && $with_allow->{'data'} =~ m|$media_id : media|,
    'for-image includes hand tags and inherited parents'
);

my $denied = command( 'image-set', "$image_sum photograph deny" );
ok( $denied->{'mode'} eq 'true' && $denied->{'data'} =~ m| : deny$|,
    'image-set reports a deny decision' );
my $with_deny = command( 'for-image', $image_sum );
ok( $with_deny->{'data'} eq "image : $image_sum : tags : none\n",
    'for-image reports an empty result as text' );
my $unset = command( 'image-unset', "$image_sum photograph" );
ok( $unset->{'mode'} eq 'true' && $unset->{'data'} =~ m| : unset$|,
    'image-unset reports the removed hand decision' );

my $cleared = command( 'rule-clear', 'photograph' );
ok( $cleared->{'mode'} eq 'true'
        && $cleared->{'data'} eq "rule cleared : $photo_id : photograph",
    'rule-clear returns the tag as text'
);
my $listed = command( 'list', '' );
ok( $listed->{'mode'} eq 'size'
        && $listed->{'data'}
        =~ m|$photo_id : photograph : parents : $media_id : rule : none|,
    'list includes parents and rule state'
);

my $merged = command( 'merge', 'photograph media' );
ok( $merged->{'mode'} eq 'true'
        && $merged->{'data'} eq "merged : $photo_id : "
        . "into : $media_id : media",
    'merge returns the retained alias and target'
);
my $alias = command( 'resolve', $photo_id );
ok( $alias->{'mode'} eq 'true'
        && $alias->{'data'} eq "resolved : $photo_id : $media_id",
    'resolve follows an alias through the command wrapper'
);

my $invalid = command( 'image-set', "$image_sum media perhaps" );
ok( $invalid->{'mode'} eq 'false'
        && $invalid->{'data'} eq 'decision must be allow or deny',
    'image-set refuses an unknown decision'
);
my $usage = command( 'rename', 'media' );
ok( $usage->{'mode'} eq 'false' && $usage->{'data'} =~ m|^usage : rename|,
    'argument failures use text replies' );

print "\n$pass passed, $fail failed\n";
exit( $fail ? 1 : 0 );

#,,,.,,,,,,,.,,,,,.,.,,,,,.,,,,.,,,..,,,,,...,..,,...,...,.,,,,,.,,,.,.,,,,,,,
#MH6426HLBHEHUYGDNFFL2BXQNNI3SZRMJQPQAH4WMSLM4M56FOOOTXYHJUH4MY5YHQZYL2IHMGERS
#\\\|F7QYRRRTWWFFCGK2ZWT2ERP2NJAHJBIPSYFVD7MGEHPLL6LSOTP \ / AMOS7 \ YOURUM ::
#\[7]BHIREK6ERFEOAKM4J6TDL3AVE6AOM67F6MDUXFPT6POEJAMPO2BA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::

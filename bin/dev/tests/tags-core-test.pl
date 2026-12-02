#!/usr/bin/perl
## [:< ##
## standalone tags core tests [ scratch data dir, no zenka ] ##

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
    |;

my $scratch
    = tempdir( 'protocol-7-tags-test-XXXXXX', TMPDIR => 1, CLEANUP => 1 );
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

sub ids {
    my $reply = shift;
    return join ',', sort map { $_->{'id'} } @{ $reply->{'data'} };
}

my $starter = $code{'tags.resolve'}->('safe-for-all-audiences');
ok( $starter->{'mode'} eq 'true', 'starter tag imported from cfg' );
my $initial_count = @{ $code{'tags.list'}->()->{'data'} };
$code{'tags.init_code'}->();
ok( @{ $code{'tags.list'}->()->{'data'} } == $initial_count,
    'starter import runs only once' );

my $media_reply = $code{'tags.create'}->('media');
my $media       = $media_reply->{'data'};
ok( $media_reply->{'mode'} eq 'true' && $media->{'id'} =~ m|^[A-Z2-7]{7}$|,
    'create returns a canonical AMOS id' );
my $identity    = join ':', 'media', $media->{'created'};
my $expected_id = $code{'chk-sum.amos'}->( \$identity );
ok( $media->{'id'} eq $expected_id,
    'id hashes first name and creation ntime' );

my $photo_reply = $code{'tags.create'}->( 'photograph', [ $media->{'id'} ] );
my $photo       = $photo_reply->{'data'};
ok( $photo_reply->{'mode'} eq 'true'
        && join( ',', @{ $photo->{'parents'} } ) eq $media->{'id'},
    'create accepts optional parents'
);

my $remove = $code{'tags.remove-parent'}->( $photo->{'id'}, 'media' );
ok( $remove->{'mode'} eq 'true' && @{ $remove->{'data'}->{'parents'} } == 0,
    'remove-parent removes a direct edge' );
ok( @{ $code{'tags.descendants'}->('media')->{'data'} } == 0,
    'removed child no longer appears in descendants'
);
my $add = $code{'tags.add-parent'}->( 'photograph', 'media' );
ok( $add->{'mode'} eq 'true', 'add-parent restores the edge' );

my $landscape_reply = $code{'tags.create'}->( 'landscape', ['photograph'] );
my $landscape       = $landscape_reply->{'data'};
my $descendants     = $code{'tags.descendants'}->('media');
ok( $descendants->{'mode'} eq 'true'
        && ids($descendants) eq
        join( ',', sort $photo->{'id'}, $landscape->{'id'} ),
    'descendants include direct and indirect children'
);

my $loop = $code{'tags.add-parent'}->( 'media', 'landscape' );
ok( $loop->{'mode'} eq 'false' && $loop->{'data'} =~ m|loop|,
    'add-parent refuses a loop' );
my $self_loop = $code{'tags.add-parent'}->( 'media', 'media' );
ok( $self_loop->{'mode'} eq 'false', 'add-parent refuses a self loop' );

my $rename = $code{'tags.rename'}->( 'landscape', 'wilderness' );
ok( $rename->{'mode'} eq 'true'
        && $rename->{'data'}->{'id'} eq $landscape->{'id'}
        && $rename->{'data'}->{'first-name'} eq 'landscape',
    'rename changes only the label'
);
ok( $code{'tags.resolve'}->('wilderness')->{'data'} eq $landscape->{'id'}
        && $code{'tags.resolve'}->('landscape')->{'mode'} eq 'false',
    'resolve uses the current name after rename'
);

my $merge = $code{'tags.merge'}->( 'photograph', 'media' );
ok( $merge->{'mode'} eq 'true'
        && $merge->{'data'}->{'alias'} eq $photo->{'id'},
    'merge reports the retained old id alias'
);
ok( $code{'tags.resolve'}->( $photo->{'id'} )->{'data'} eq $media->{'id'},
    'resolve follows the merge alias' );
ok( $code{'tags.resolve'}->('photograph')->{'mode'} eq 'false',
    'merged node no longer resolves as a canonical name'
);
my $after_merge = $code{'tags.descendants'}->('media');
ok( ids($after_merge) eq $landscape->{'id'},
    'merge rewires children into the surviving parent graph' );
my $list = $code{'tags.list'}->();
ok( scalar( grep { $_->{'id'} eq $photo->{'id'} } @{ $list->{'data'} } ) == 0,
    'list excludes merged nodes'
);

my $parsed = $code{'tags.rule.parse'}->('metrics.blur < 80');
ok( $parsed->{'mode'} eq 'true'
        && $parsed->{'data'}->{'key'} eq 'metrics.blur'
        && $parsed->{'data'}->{'op'} eq '<',
    'rule parser returns a comparison tree'
);
my $combined
    = $code{'tags.rule.parse'}->( 'metrics.blur < 80 and metrics.brightness '
        . '>= 20 or metrics.clip.high.r > '
        . '0.9' );
ok( $combined->{'mode'} eq 'true'
        && $combined->{'data'}->{'type'} eq 'or'
        && $combined->{'data'}->{'left'}->{'type'} eq 'and',
    'and binds more tightly than or'
);
ok( $code{'tags.rule.parse'}->('metrics.blur < 80 and system "touch pwned"')
        ->{'mode'} eq 'false',
    'rule parser rejects executable text'
);
ok( $code{'tags.rule.parse'}->('brightness < 80')->{'mode'} eq 'false',
    'rule parser restricts keys to metrics' );

my $ops_ok = 1;
for my $case (
    [ '<',  79, 80, 1 ],
    [ '<=', 80, 80, 1 ],
    [ '>',  81, 80, 1 ],
    [ '>=', 80, 80, 1 ],
    [ '==', 80, 80, 1 ],
    [ '!=', 81, 80, 1 ],
    [ '<',  81, 80, 0 ],
) {
    my ( $op, $actual, $expected, $result ) = @{$case};
    my $evaluation = $code{'tags.rule.evaluate'}
        ->( "metrics.blur $op $expected", { 'metrics.blur' => $actual } );
    $ops_ok = 0
        if $evaluation->{'mode'} ne 'true'
        || !$evaluation->{'data'} != !$result;
}
ok( $ops_ok, 'rule evaluation implements every comparison operator' );
my $precedence = $code{'tags.rule.evaluate'}->(
    $combined->{'data'},
    {   'metrics.blur'        => 100,
        'metrics.brightness'  => 20,
        'metrics.clip.high.r' => 1,
    }
);
ok( $precedence->{'mode'} eq 'true' && $precedence->{'data'},
    'rule evaluation preserves and \ or precedence'
);
my $non_numeric = $code{'tags.rule.evaluate'}
    ->( 'metrics.blur < 80', { 'metrics.blur' => 'not-a-number' } );
ok( $non_numeric->{'mode'} eq 'true' && !$non_numeric->{'data'},
    'non-numeric metric values do not match' );

my $record_dir = "$scratch/opencv-records";
make_path($record_dir);
$data{'tags.opencv_record_dir'} = $record_dir;

my $starter_blurry_id = $code{'tags.resolve'}->('blurry')->{'data'};
my $starter_very      = $code{'tags.storage.load'}
    ->( $code{'tags.resolve'}->('very-blurry')->{'data'} );
ok( join( ',', @{ $starter_very->{'parents'} } ) eq $starter_blurry_id
        && $starter_very->{'rule'} eq 'metrics.blur < 30',
    'starter rules import with their parent graph'
);
my $starter_image_sum = 'B' x 77;
my $starter_record    = $code{'format.inline-nested.encode'}->(
    [   [ 'format',             'protocol-7 opencv detection v1' ],
        [ 'image-checksum',     $starter_image_sum ],
        [ 'metrics.blur',       '20' ],
        [ 'metrics.brightness', '120' ],
    ]
);
$code{'file.write'}
    ->( "$record_dir/$starter_image_sum.metrics.p7", $starter_record );
my $starter_derived = $code{'tags.for-image'}->($starter_image_sum);
my $starter_names   = join ',',
    map { $ARG->{'name'} } @{ $starter_derived->{'data'} };
ok( $starter_derived->{'mode'} eq 'true'
        && $starter_names eq 'blurry,quality-issue,very-blurry',
    'blur 20 is very-blurry, blurry and quality-issue'
);

my $quality = $code{'tags.create'}->( 'test-quality', ['media'] )->{'data'};
my $blurry
    = $code{'tags.create'}->( 'test-blurry', ['test-quality'] )->{'data'};
my $manual   = $code{'tags.create'}->('manual-review')->{'data'};
my $rule_set = $code{'tags.rule.set'}->( 'test-blurry', 'metrics.blur < 80' );
ok( $rule_set->{'mode'} eq 'true'
        && $code{'tags.storage.load'}->( $blurry->{'id'} )->{'rule'} eq
        'metrics.blur < 80',
    'rule set persists in the tag node'
);
ok( $code{'tags.rule.set'}->( 'test-blurry', 'metrics.blur < system' )
        ->{'mode'} eq 'false',
    'rule set refuses an invalid replacement'
);

my $image_sum      = 'A' x 77;
my $metrics_record = $code{'format.inline-nested.encode'}->(
    [   [ 'format',                   'protocol-7 opencv detection v1' ],
        [ 'image-checksum',           $image_sum ],
        [ 'metrics.blur',             '42.5' ],
        [ 'metrics.brightness',       '120' ],
        [ 'metrics.clip.high.r',      '0.01' ],
        [ 'metrics.hsv.dominant-hue', '45' ],
    ]
);
$code{'file.write'}->( "$record_dir/$image_sum.metrics.p7", $metrics_record );
$code{'tags.image.set'}->( $image_sum, 'blurry', 1 );
my $derived          = $code{'tags.for-image'}->($image_sum);
my $derived_expected = join ',', sort $media->{'id'}, $quality->{'id'},
    $blurry->{'id'};
ok( $derived->{'mode'} eq 'true' && ids($derived) eq $derived_expected,
    'for-image decodes metrics and includes rule tags and ancestors'
);

$code{'tags.rule.set'}->( 'manual-review', 'metrics.blur >= 80' );
my $hand_allow = $code{'tags.image.set'}->( $image_sum, 'manual-review' );
my $with_hand  = $code{'tags.for-image'}->($image_sum);
ok( $hand_allow->{'mode'} eq 'true' && scalar(
        grep { $_->{'id'} eq $manual->{'id'} } @{ $with_hand->{'data'} }
    ),
    'positive hand tag wins over a false rule'
);
my $hand_deny     = $code{'tags.image.set'}->( $image_sum, 'test-blurry', 1 );
my $with_negation = $code{'tags.for-image'}->($image_sum);
ok( $hand_deny->{'mode'} eq 'true' && ids($with_negation) eq $manual->{'id'},
    'hand negation suppresses a true rule and its inherited ancestors'
);
my $unset          = $code{'tags.image.unset'}->( $image_sum, 'test-blurry' );
my $after_unset    = $code{'tags.for-image'}->($image_sum);
my $unset_expected = join ',', sort $media->{'id'}, $quality->{'id'},
    $blurry->{'id'}, $manual->{'id'};
ok( $unset->{'mode'} eq 'true' && ids($after_unset) eq $unset_expected,
    'image unset exposes rule evaluation again' );
my $rule_removed = $code{'tags.rule.set'}->( 'test-blurry', undef );
$code{'tags.image.set'}->( $image_sum, 'test-blurry', 1 );
my $without_rule = $code{'tags.for-image'}->($image_sum);
ok( $rule_removed->{'mode'} eq 'true'
        && !exists $rule_removed->{'data'}->{'rule'}
        && ids($without_rule) eq $manual->{'id'},
    'removing a rule leaves explicit hand decisions intact'
);

print "\n$pass passed, $fail failed\n";
exit( $fail ? 1 : 0 );

#,,..,,,,,,..,,..,.,,,,,.,.,,,,,,,,..,...,...,..,,...,...,...,.,,,...,.,,,,,,,
#WENXR6IU6XJ3OL3Q5W5ZI4QBEIRC5UQ4H77IKXNCK2KMN6KNFOQK6S7V3LFH2MALQXPLWX2QOHXX4
#\\\|5LR7WOBD2ICENPWVM34QI53GRGFXSTPU2ZGXKFXO5ZWZHLTUCB4 \ / AMOS7 \ YOURUM ::
#\[7]QRUPFOZB3STF4QQXZTGBWRRFVKE5JY63NFDRRSYUZ33KA5IUHEBY 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::

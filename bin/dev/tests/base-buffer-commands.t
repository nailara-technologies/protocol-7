#!/usr/bin/env perl

## shared base grants and ram buffer commands [ brief 127a ] : the real  ##
## access parser and translated command sources over native buffer lines ##

use v5.32;
use utf8;
use strict;
use warnings;
use English;

use Cwd                   qw| abs_path |;
use File::Spec::Functions qw| catfile |;
use FindBin               qw| $RealBin |;
use List::Util            qw| uniq |;
use Test::More;

use constant TRUE  => 5;
use constant FALSE => 0;

our ( %data, %code, $reply );

my $root;

BEGIN {
    $root = abs_path( catfile( $FindBin::RealBin, qw| .. .. .. | ) );
    unshift @INC, "$root/data/lib-path/pm";
}

use AMOS7::NTIME              qw| ntime_to_b32 |;
use AMOS7::Console::Buffer    ();
use AMOS7::Protocol::P7Syntax qw| p7_syntax__translate |;

my $cmd_header = q{my $call = {}; if ( ref( $ARG[0] ) eq 'HASH' ) }
    . q{{ $call = $ARG[0] } else { $call->{'args'} = $ARG[0] }};

sub compile_module {
    my $name = shift;
    my $path = catfile( $root, 'src', $name );
    open( my $fh, '<:encoding(UTF-8)', $path ) or die $OS_ERROR;
    my $src = join( '', <$fh> );
    close($fh);
    my $perl = p7_syntax__translate($src);
    $code{$name}
        = eval "no bytes; sub {\n$cmd_header\n# line 1 \"$name\"\n$perl\n}"
        // die "compile $name : $EVAL_ERROR";
}

sub read_text {
    my $path = shift;
    open( my $fh, '<:encoding(UTF-8)', $path ) or die "$path : $OS_ERROR";
    my $text = join( '', <$fh> );
    close($fh);
    return $text;
}

$code{'base.log'}          = sub {TRUE};
$code{'base.logs'}         = sub {TRUE};
$code{'base.reverse-sort'} = sub {
    my @list = ref $_[0] eq 'HASH' ? keys $_[0]->%* : @ARG;
    return sort { length $b <=> length $a } reverse sort grep {defined} @list;
};
$code{'base.access.special-user-map'} = sub { return $_[0] };
$code{'base.code.exists'}             = sub {FALSE};
$code{'base.cfg_bool'} = sub { ( $_[0] // '' ) eq 'yes' ? TRUE : FALSE };
$code{'base.cnt_s'}    = sub { $_[0] == 1               ? ''   : 's' };
$code{'base.eval.comp_regex'} = sub {
    my $regex = eval {qr{$_[0]}};
    my $error = $EVAL_ERROR;
    return wantarray ? ( $regex, \$error ) : $regex;
};
$code{'base.perlmod.loaded'} = sub {TRUE};
$code{'base.perlmod.load'}   = sub {TRUE};

no strict 'refs';
*{'main::encode_b32r'} = sub { return 'X' x length( $_[0] // '' ) };
use strict 'refs';

##[ shared base grants ]######################################################

compile_module('base.parser.access_conf');
$data{'base'}{'cmd_list'}{'usr'}
    = 'commands heart name verify-instance src-age';
$data{'base'}{'cmd_list'}{'read'}
    = 'show-buffer filter-buffer load-times config-keys-list';
$data{'access'}{'cmd'}{'usr'} = {
    '*'    => 'heart zenka-only',
    'cube' => 'cube-only',
};
$data{'regex'}{'base'}{'usr_str'}
    = qr|(?:unix-)?[0-9a-zA-Z][0-9a-zA-Z\-_]{0,31}|;
$data{'regex'}{'base'}{'cmdrp'} = qr|[0-9a-zA-Z\-_\[\]\.]{1,}|;
$data{'system'}{'access'}{'wildcards'}{'allow'} = 'yes';
is( $code{'base.parser.access_conf'}->(), 0, 'access masks compile' );
my @star = split( m|\s+|, $data{'access'}{'cmd'}{'usr'}{'*'} );
my @cube = split( m|\s+|, $data{'access'}{'cmd'}{'usr'}{'cube'} );
is_deeply(
    [ sort @star ],
    [qw| commands heart name src-age verify-instance zenka-only |],
    'harmless shared and zenka usr star grants form a union'
);
is_deeply(
    [ sort @cube ],
    [qw| config-keys-list cube-only filter-buffer load-times show-buffer |],
    'read-only shared and zenka cube grants form a union'
);
is( scalar @star, scalar uniq(@star), 'usr star union has no duplicates' );
is( scalar @cube, scalar uniq(@cube), 'cube union has no duplicates' );
ok( 'heart' =~ $data{'access'}{'cmd'}{'regex'}{'usr'}{'*'},
    'harmless shared command is callable through usr star'
);
ok( 'zenka-only' =~ $data{'access'}{'cmd'}{'regex'}{'usr'}{'*'},
    'zenka-specific usr star grant remains callable'
);
ok( 'filter-buffer' =~ $data{'access'}{'cmd'}{'regex'}{'usr'}{'cube'},
    'read-only shared command is callable through cube'
);
ok( 'config-keys-list' =~ $data{'access'}{'cmd'}{'regex'}{'usr'}{'cube'},
    'config key inspection is callable through cube' );
ok( 'cube-only' =~ $data{'access'}{'cmd'}{'regex'}{'usr'}{'cube'},
    'zenka-specific cube grant remains callable' );

foreach my $command (
    qw| show-buffer filter-buffer load-times config-keys-list reload
    buffer-erase buffer-erase-level |
) {
    ok( $command !~ $data{'access'}{'cmd'}{'regex'}{'usr'}{'*'},
        "$command is not granted through usr star" );
}
foreach my $command (qw| reload buffer-erase buffer-erase-level |) {
    ok( $command !~ $data{'access'}{'cmd'}{'regex'}{'usr'}{'cube'},
        "$command has no shared cube grant" );
}

delete $data{'access'}{'cmd'}{'usr'}{'cube'};
is( $code{'base.parser.access_conf'}->(),
    0, 'access masks compile without a local cube grant' );
ok( 'filter-buffer' =~ $data{'access'}{'cmd'}{'regex'}{'usr'}{'cube'},
    'the read-only tier creates a cube grant without a local line'
);
ok( 'filter-buffer' !~ $data{'access'}{'cmd'}{'regex'}{'usr'}{'*'},
    'creating the cube grant does not widen usr star'
);
ok( 'reload' !~ $data{'access'}{'cmd'}{'regex'}{'usr'}{'cube'},
    'the new cube grant has no state-altering command'
);

$data{'access'}{'cmd'}{'usr'}{'*'}
    = 'heart zenka-only reload buffer-erase buffer-erase-level';
$code{'base.parser.access_conf'}->();
foreach my $command (qw| reload buffer-erase buffer-erase-level |) {
    ok( $command =~ $data{'access'}{'cmd'}{'regex'}{'usr'}{'*'},
        "explicit local $command grant remains" );
}

my $base_cfg = read_text("$root/cfg/base-commands");
$base_cfg =~ s|\\\s*\n| |g;
my ($configured_usr) = $base_cfg =~ m|^access\.cmd\.usr\.\*\s*=\s*([^\n]+)|m;
my ($configured_read)
    = $base_cfg =~ m|^access\.cmd\.usr\.cube\s*=\s*([^\n]+)|m;
is_deeply(
    [ split( m|\s+|, $configured_usr // '' ) ],
    [qw| commands heart name verify-instance src-age |],
    'the harmless usr star tier'
);
is_deeply(
    [ split( m|\s+|, $configured_read // '' ) ],
    [qw| show-buffer filter-buffer load-times config-keys-list |],
    'the read-only cube tier'
);
my ($parser_configured_usr)
    = $base_cfg =~ m|^base\.cmd_list\.usr\s*=\s*([^\n]+)|m;
my ($parser_configured_read)
    = $base_cfg =~ m|^base\.cmd_list\.read\s*=\s*([^\n]+)|m;
is_deeply(
    [ split( m|\s+|, $parser_configured_usr // '' ) ],
    [ split( m|\s+|, $configured_usr        // '' ) ],
    'usr star runtime and generator-facing keys agree'
);
is_deeply(
    [ split( m|\s+|, $parser_configured_read // '' ) ],
    [ split( m|\s+|, $configured_read        // '' ) ],
    'cube runtime and generator-facing keys agree'
);
like(
    $base_cfg,
    qr|state-altering commands stay only in explicit zenka\.v7|,
    'the config names the state-altering commands as local-only'
);
like(
    read_text("$root/cfg/shared-params"),
    qr|\[load_config_file:'base-commands'\]|,
    'shared params loads the base grants'
);

##[ buffer fixture ]##########################################################

my $base_ntime = 10_000_000;
my @stamp      = map { ntime_to_b32( $base_ntime + $ARG * 1000 ) } 0 .. 7;
my @message    = (
    'hit old',
    'miss 12345',
    'hit middle',
    'miss quiet',
    'hit 12345',
    'miss loud',
    'hit new',
    'miss tail'
);
my @level = qw| 1 0 2 1 0 2 1 3 |;
my @lines = map {"$stamp[$ARG] $level[$ARG] $message[$ARG]"} 0 .. 7;
%data = ();
$data{'buffer'}{'zenka'} = {
    data    => [@lines],
    overrun => { count => 13 },
};

compile_module($_) for qw| base.cmd.show-buffer base.cmd.filter-buffer |;

sub command {
    my ( $name, $args ) = @ARG;
    $reply = {};
    return $code{$name}->( { session_id => 7, args => $args } );
}

sub show {
    return command( 'base.cmd.show-buffer', $_[0] );
}

sub filter {
    return command( 'base.cmd.filter-buffer', $_[0] );
}

sub output {
    my $result = shift;
    is( $result->{'mode'}, 'size', $_[0] // 'command succeeds' )
        if defined $_[0];
    return $result->{'data'};
}

sub messages {
    my $text     = shift;
    my @messages = map {
        my $message = $ARG;
        $message =~ s|^\S+ \d+ ||;
        $message
    } grep {length} split( m|\n|, $text );
    return \@messages;
}

##[ show-buffer ]#############################################################

is_deeply(
    messages( output( show('zenka 3 hit'), 'old tail form succeeds' ) ),
    ['hit new'], 'old form tails before it filters' );
is_deeply(
    messages( output( show('zenka 4 hit') ) ),
    [ 'hit 12345', 'hit new' ],
    'old form with a wider tail'
);
is( output( show('zenka') ),
    join( '', map {"$ARG\n"} @lines ),
    'old form without arguments returns every line'
);
is( output( show('zenka 12345') ),
    join( '', map {"$ARG\n"} @lines ),
    'five digits remain a tail count in the old form'
);
is_deeply(
    messages( output( show('zenka :2:hit'), 'match-limited form succeeds' ) ),
    [ 'hit 12345', 'hit new' ],
    'match limit filters the whole buffer before taking the newest matches'
);
is_deeply( messages( output( show('zenka :1:12345') ) ),
    ['hit 12345'], 'digits after a match limit are a pattern' );
is_deeply(
    messages( output( show('zenka :2:') ) ),
    [ 'hit new', 'miss tail' ],
    'match limit without a pattern tails the buffer'
);
is( show('zenka :0:hit')->{'mode'}, 'false', 'zero match count is refused' );
is( show('zenka :2:(')->{'mode'},   'false', 'invalid pattern is refused' );
is( show('missing')->{'data'},      'no such buffer', 'missing buffer' );

##[ ranges ]##################################################################

is_deeply(
    messages(
        output(
            filter("zenka from=$stamp[2] to=$stamp[6]"),
            'range filter succeeds'
        )
    ),
    [ 'hit middle', 'miss quiet', 'hit 12345', 'miss loud' ],
    'from is inclusive and to is exclusive'
);
is_deeply(
    messages( output( filter("zenka from=$stamp[5]") ) ),
    [ 'miss loud', 'hit new', 'miss tail' ],
    'from without to reaches the newest line'
);
is_deeply(
    messages( output( filter("zenka to=$stamp[2]") ) ),
    [ 'hit old', 'miss 12345' ],
    'to without from starts at the oldest line'
);
is_deeply(
    messages(
        output(
            filter("zenka around=$stamp[3] window=1"),
            'around filter succeeds'
        )
    ),
    [ 'hit middle', 'miss quiet', 'hit 12345' ],
    'around selects its window by binary search'
);
is_deeply(
    messages( output( filter("zenka around=$stamp[3] window=1 level=0") ) ),
    ['hit 12345'], 'level applies inside an around window' );
my $between = ntime_to_b32( $base_ntime + 3500 );
is_deeply( messages( output( filter("zenka around=$between window=0") ) ),
    ['miss quiet'], 'an equal-distance anchor chooses the older line' );
is( output( filter("zenka from=$stamp[6] to=$stamp[2]") ),
    '', 'a reversed range is empty' );

##[ levels, patterns and limits ]#############################################

my %level_messages = (
    '0'   => [ 'miss 12345', 'hit 12345' ],
    '0-1' =>
        [ 'hit old', 'miss 12345', 'miss quiet', 'hit 12345', 'hit new' ],
    '<=1' =>
        [ 'hit old', 'miss 12345', 'miss quiet', 'hit 12345', 'hit new' ],
    '>=2' => [ 'hit middle', 'miss loud', 'miss tail' ],
    '2-'  => [ 'hit middle', 'miss loud', 'miss tail' ],
    '2'   => [ 'hit middle', 'miss loud' ],
);

foreach my $spec ( sort keys %level_messages ) {
    is_deeply( messages( output( filter("zenka level=$spec") ) ),
        $level_messages{$spec}, "level=$spec" );
}
is_deeply( messages( output( filter('zenka level<=1') ) ),
    $level_messages{'<=1'}, 'console-search level<=spec spelling' );
is_deeply(
    messages( output( filter('zenka :2:hit') ) ),
    [ 'hit 12345', 'hit new' ],
    'filter takes the newest matches after range and level selection'
);
is_deeply( messages( output( filter('zenka :1:12345') ) ),
    ['hit 12345'], 'digits after filter match limit are a pattern' );
is_deeply( messages( output( filter('zenka :1: 12345') ) ),
    ['hit 12345'], 'detached filter pattern has the same grammar' );
is( filter('zenka level=bogus')->{'mode'}, 'false', 'bad level is refused' );
like( filter("zenka from=bogus")->{'data'},
    qr|ntime-b32|, 'bad stamp is refused' );
is( filter("zenka from=$stamp[1] around=$stamp[2]")->{'mode'},
    'false', 'from and around are exclusive' );
is( filter('zenka window=1')->{'mode'},
    'false', 'window without around is refused' );
is( filter('zenka :0:')->{'mode'},
    'false', 'zero filter match count is refused' );
is( filter('zenka (')->{'mode'}, 'false', 'bad filter regex is refused' );
is( filter('missing')->{'data'}, 'no such buffer', 'filter missing buffer' );

##[ overrun ]#################################################################

my $before = ntime_to_b32( $base_ntime - 1 );
my $trimmed
    = output( filter("zenka from=$before"), 'overrun range succeeds' );
like(
    $trimmed,
    qr|\A: buffer 'zenka' : requested range starts before oldest|,
    'a range before the oldest line starts with a notice'
);
like(
    $trimmed,
    qr|\[ overrun 13 \]|,
    'the notice includes the overrun count'
);
is( ( split( m|\n|, $trimmed ) )[1],
    $lines[0], 'the first buffer line follows the notice unchanged' );
unlike(
    output( filter("zenka from=$stamp[0]") ),
    qr|requested range|,
    'a range at the oldest line has no notice'
);
like( output( filter("zenka around=$stamp[0] window=2") ),
    qr|overrun 13|,
    'an around window clipped at the oldest line has a notice' );

##[ generated command entries ]###############################################

my @missing;
foreach my $start ( glob("$root/cfg/zenki/*/zenka.v7") ) {
    ( my $path = $start ) =~ s|zenka\.v7$|subroutines.load-early|;
    my $text = -f $path ? read_text($path) : '';
    foreach my $command (qw| filter-buffer config-keys-list |) {
        push( @missing, "$path : $command" )
            if $text !~ m|^base\.cmd\.\Q$command\E$|m;
    }
}
is_deeply( \@missing, [], 'every zenka whitelist has shared read commands' );

done_testing();

#,,,,,,,,,,,,,.,,,,..,,.,,,..,.,,,,,,,,.,,,,.,..,,...,...,...,,..,,..,,..,.,,,
#TNBFWJEDORKF23SOQPSQAOMOQ63QGAD2I6RPA6ICZFEGTTERD5FIVAPCWRFULZQTT7VY2K72TLBW6
#\\\|NIB5BS7PVJDVZH2AWZU37WUTSIILDVJYXNY6P35EK6B3JXWEDSA \ / AMOS7 \ YOURUM ::
#\[7]42H2SKVYEE36Q7MSK65M676HM4FHRE77URNBJOGUNRYO5K5BRIAI 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::

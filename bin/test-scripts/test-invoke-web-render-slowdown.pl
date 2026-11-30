#!/usr/bin/env perl
use v5.32;
use strict;
use English;
use warnings;

## render slowdown notices [ stubbed statistics and notification routes ] ##

use Test::More;
use File::Spec;
use Cwd     qw| abs_path |;
use FindBin qw| $RealBin |;

BEGIN {
    my $root = abs_path(
        File::Spec->rel2abs(
            File::Spec->catdir(
                $RealBin, File::Spec->updir, File::Spec->updir
            )
        )
    );
    $main::root_path = $root;
}
use constant TRUE  => 5;
use constant FALSE => 0;

my $root_path = $main::root_path;
our %code;
our %data;
my @sent;

sub translate_code {
    my $code = shift;
    $code =~ s|<\[(\$[A-Za-z]\w*)\]>(?=\s*->)|"\$code{$1}"|eg;
    $code =~ s|<\[(\$[A-Za-z]\w*)\]>|"\$code{$1}->()"|eg;
    $code =~ s{<\[([A-Za-z][-\w.]*)\]>(?=\s*->)}{chr(36).qq|code{'$1'}|}eg;
    $code =~ s{<\[([A-Za-z][-\w.]*)\]>}{chr(36).qq|code{'$1'}->()|}eg;
    $code =~ s{<([a-z][-\w.]*)>}{
        my @keys = split m|\.|, $1;
        chr(36).qq|data{'| . join( "'}{'", @keys ) . qq|'}|
    }ge;
    return $code;
}

sub load_module {
    my $name = shift;
    my $path = File::Spec->catfile( $root_path, 'src', $name );
    open my $fh, '<:encoding(UTF-8)', $path or die "$path : $OS_ERROR";
    local $INPUT_RECORD_SEPARATOR = undef;
    my $src = <$fh>;
    close $fh;
    $src =~ s{\n#[^\n]*\z}{\n} while $src =~ m{\n#[,\[\\|:][^\n]*\z};
    my @seg = split m{('(?:[^'\\]|\\.)*'|"(?:[^"\\]|\\.)*"|\#[^\n]*)}x,
        $src, -1;

    for ( my $i = 0; $i < @seg; $i += 2 ) {
        $seg[$i] = translate_code( $seg[$i] );
    }
    my $sub = eval "sub { ${\(join '', @seg)} }";
    die "compile error in $name : $EVAL_ERROR" if $EVAL_ERROR;
    $code{$name} = $sub;
}

load_module('invoke-web.stats.render_slowdown');

{

    package FakeStats;

    sub new {
        my ( $class, $rows ) = @_;
        return bless { 'rows' => $rows }, $class;
    }

    sub selectall_arrayref {
        my ( $self, $query, $attr, @bind ) = @_;
        $self->{'query'} = $query;
        $self->{'bind'}  = \@bind;
        return [ reverse @{ $self->{'rows'} } ];
    }
}

$code{'protocol-7.route-send'} = sub { push @sent, $_[0]; return TRUE };

sub render {
    my ( $per_pass, $ended_at, $stall ) = @_;
    return {
        'result'         => 'done',
        'install'        => 'default',
        'model'          => 'qwen-image',
        'width'          => 1536,
        'height'         => 1120,
        'steps'          => 20,
        'passes'         => 2,
        'secs_denoise'   => $per_pass * 40,
        'ended_at'       => $ended_at,
        'psi_mem_full_s' => $stall // 0,
        'psi_io_full_s'  => 0,
    };
}

sub record {
    my ( $rows, $row ) = @_;
    push @$rows, $row;
    my $stats = FakeStats->new($rows);
    $code{'invoke-web.stats.render_slowdown'}->( $stats, $row );
    return $stats;
}

my @rows;
my $time = 100;
foreach ( 1 .. 6 ) {
    record( \@rows, render( 10, $time++ ) );
}
is( scalar @sent, 0, 'fewer than seven baseline samples give no verdict' );
my $stats = record( \@rows, render( 30, $time++ ) );
is( scalar @sent, 0, 'one slow render gives no notice' );
like( $stats->{'query'}, qr{LIMIT 64}, 'the statistics query is bounded' );

@rows = ();
%data = ();
$time = 100;
record( \@rows, render( 10, $time++ ) ) for 1 .. 7;
record( \@rows, render( 30, $time++ ) );
record( \@rows, render( 30, $time++ ) );
is( scalar @sent, 0, 'two slow renders give no notice' );
record( \@rows, render( 30, $time++, 2 ) );
is( scalar @sent, 1, 'the third slow render sends exactly one notice' );
is( $sent[0]->{'command'}, 'notify.warn', 'slowdown uses the warning route' );
like(
    $sent[0]->{'call_args'}{'args'},
    qr{renders slowed down : qwen-image 1536x1120 : 30\.00 s per pass, usual 10\.00 s : 3 in a row : high memory stall : check host pressure},
    'the notice reports the current and unchanged healthy baseline'
);
record( \@rows, render( 30, $time++ ) );
is( scalar @sent, 1, 'a fourth slow render sends no second notice' );
like(
    $sent[0]->{'call_args'}{'args'},
    qr{usual 10\.00 s},
    'slow renders do not raise the baseline'
);
record( \@rows, render( 10, $time++ ) );
is( scalar @sent, 2, 'a render back under the threshold sends one recovery' );
is( $sent[1]->{'command'}, 'notify.info', 'recovery uses the info route' );
like(
    $sent[1]->{'call_args'}{'args'},
    qr{renders back to normal : qwen-image : 10\.00 s per pass},
    'the recovery line reports the restored speed'
);

done_testing();

#,,,.,,..,,.,,.,.,,,.,,.,,,,.,,.,,..,,.,,,.,,,..,,...,..,,,..,,,,,...,.,,,,,.,
#LN6DX7YCDJSXW4BYJYC7DXFFY676YYLHZELLPHNTKCFNTB2AZWI3W7TP36YTXY5PM5JXFRLOXFASQ
#\\\|QWNRFRKKLPBVIFEVKYB7VNE35JOBH3OJT5HNIS73B35CQSHIC3Y \ / AMOS7 \ YOURUM ::
#\[7]D5HIJPSXEP5GU3LNZI4QQFRRO7AES5RAWUG5ZRN6GN4NRMKJ3EDQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::

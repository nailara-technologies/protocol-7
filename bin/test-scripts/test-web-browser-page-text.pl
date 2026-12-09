#!/usr/bin/env perl
use v5.32;
use utf8;
use strict;
use English;
use warnings;

## web-browser.page-text : pure parts with stand-ins, then the same modules ##
## against a local http server, in a process of its own under xvfb-run      ##

use Cwd qw| abs_path |;
use Encode;
use File::Spec;
use File::Temp qw| tempdir |;
use FindBin    qw| $RealBin |;
use IO::Socket::IP;
use POSIX       ();
use Time::HiRes qw| sleep |;
use bytes       ();

use constant TRUE  => 5;
use constant FALSE => 0;

binmode STDOUT, ':encoding(UTF-8)';
$OUTPUT_AUTOFLUSH = 1;

my $root = abs_path(
    File::Spec->catdir( $RealBin, File::Spec->updir, File::Spec->updir ) );
our %code;
our %data;
our $call;
my ( $pass, $fail ) = ( 0, 0 );
my ( @pids, $dir );               ## of the live part ##
my @encoded_b32;
sub encode_b32r { push @encoded_b32, shift; return 'encoded-text' }

sub ok {
    my ( $condition, $name ) = @ARG;
    if   ($condition) { $pass++; say "ok   - $name" }
    else              { $fail++; say "FAIL - $name" }
    return $condition;
}

sub translate_code {
    my $source = shift;
    $source =~ s|<\[(\$[A-Za-z]\w*)\]>(?=\s*->)|"\$code{$1}"|eg;
    $source =~ s|<\[(\$[A-Za-z]\w*)\]>|"\$code{$1}->()"|eg;
    $source =~ s{<\[([A-Za-z][-\w.]*)\]>(?=\s*->)}{chr(36).qq|code{'$1'}|}eg;
    $source =~ s{<\[([A-Za-z][-\w.]*)\]>}{chr(36).qq|code{'$1'}->()|}eg;
    $source =~ s{<([a-z][-\w.]*)>}{
        my @keys = split m|\.|, $1;
        chr(36).qq|data{'| . join( "'}{'", @keys ) . qq|'}|
    }ge;
    return $source;
}

sub load_module {
    my $name = shift;
    my $path = File::Spec->catfile( $root, 'src', $name );
    open my $fh, '<:encoding(UTF-8)', $path
        or die "cannot read $path : $OS_ERROR";
    local $INPUT_RECORD_SEPARATOR = undef;
    my $source = <$fh>;
    close $fh;
    my $sub = eval "use utf8; no strict 'refs'; sub { "
        . translate_code($source) . "\n}";
    die "compile error in $name : $EVAL_ERROR" if $EVAL_ERROR;
    return $code{$name} = $sub;
}

my ( @replies, @logs );
$code{'base.log'}  = sub { return 1 };
$code{'base.logs'} = sub {
    my $level = shift;
    push @logs, [ $level, sprintf shift, @ARG ];
    return 1;
};
$code{'base.callback.cmd_reply'} = sub { push @replies, [@ARG]; return };
$code{'base.interval.next'}
    = sub { return $ARG[0]{'type'} eq 'page-text-settle' ? 0.5 : 5 };

$code{'chk-sum.bmw.224.B32'}   = sub { 'S' . unpack '%32C*', shift };
$code{'base.perlmod.autoload'} = sub { eval "require $ARG[0]" or die };
load_module("web-browser.page-text.$ARG") for qw| check_url clean format
    finish open extract summarize summary_reply aia_url aia_cert aia_fetch
    aia_verify aia_retry aia_database gio aia_address_ok |;
load_module('base.reply.mode_text');
my $command = load_module('web-browser.cmd.page-text');
my $next_id = 0;

sub page_text {
    local $call = { 'args' => shift, 'reply_id' => ++$next_id };
    return $command->();
}

if ( ( $ARGV[0] // '' ) eq '--live' ) {
    eval { live(); 1 } or ok( FALSE, "live part died : $EVAL_ERROR" );
    done();
}

##[ url check ]###############################################################

my $check = $code{'web-browser.page-text.check_url'};
ok( !defined $check->($ARG), "accepted : $ARG" )
    for 'http://a.example/', 'HTTPS://a.example:8443/x?y=1#z',
    'https://bücher.example/', 'http://[::1]:80/';
ok( defined $check->($ARG), 'refused : ' . ( $ARG // 'undef' ) =~ s{\W}{.}gr )
    for undef, '', 'file:///etc/passwd', 'data:text/html,x', 'about:blank',
    'javascript:alert(1)', 'a.example', 'http:///x', "http://a/\nb",
    'http://a b/', "http://a/\e[2J", 'view-source:http://a/',
    'http://a/' . 'x' x 5000;

##[ cleaning ]################################################################

my $clean = $code{'web-browser.page-text.clean'};
my ( $text, $cut ) = $clean->(
    "\e[31mred\x{9b}2J\x{7}\0 \x{202e}ab\x{200b}\t\x{a0} "
        . "c\r\n\n\n\n é ☃ 👩\x{200d}💻 \n",
    100
);
ok( $text eq "[31mred2J ab c\n\né ☃ 👩\x{200d}💻", 'text cleaned' );
ok( !$cut,                                       'not cut' );
( $text, $cut ) = $clean->( "a\n b\x{2028}c", 100, TRUE );
ok( $text eq 'a b c', 'one line' );
( $text, $cut ) = $clean->( '☃' x 11, 10 );
ok( length $text == 10 && $cut, 'cut by characters' );
ok( ( $clean->( undef, 9 ) )[0] eq '' && ( $clean->( [], 9 ) )[0] eq '',
    'no string, no text' );

##[ reply text ]##############################################################

my $format = $code{'web-browser.page-text.format'};
my $reply  = $format->(
    {   'url'    => 'http://a.example/',
        'title'  => "t\ni\e",
        'status' => 404,
        'text'   => 'é☃' x 30000,
        'links'  => [
            [ 'bad', 'javascript:x' ],
            [ 'f',   'file:///x' ],
            map { [ "l\n$ARG", "http://a.example/$ARG" ] } 1 .. 101, 1
        ]
    }
);
ok( !utf8::is_utf8($reply), 'the reply is octets' );
my $chars = Encode::decode( 'UTF-8', "$reply", Encode::FB_CROAK );
ok( $chars =~ m{\Aurl : http://a\.example/\ntitle : t i\nstatus : 404\n\n},
    'header' );
ok( $chars =~ m{\n\[ text cut after 40000 characters \]\n}, 'text cut note' );
ok( $chars =~ m{\nlinks :\nl 1 : http://a\.example/1\n},
    'first link is a web link' );
ok( $chars =~ m{/100\n\[ only the first 100 links \]\n\z}, 'links cut note' );
ok( $format->( { 'url' => 'http://a/' } ) =~ m{no readable text},
    'empty page' );

## the real reply code : SIZE counts what is sent ##
{
    local $code{'base.callback.cmd_reply'};
    my $send = load_module('base.callback.cmd_reply');
    my $out  = '';
    $data{'base'}{'cmd_reply'}{1} = {
        'cmd'        => 'page-text',
        'cmd_id'     => 7,
        'output_fh'  => \$out,
        'session_id' => 1
    };
    local $data{'session'} = { 1 => {} };
    $send->( 1, { 'mode' => 'size', 'data' => $reply } );
    my ($size) = $out =~ m{\A\(7\)SIZE (\d+)\n};
    ok( $size == length $reply && $out eq "(7)SIZE $size\n$reply",
        'SIZE reply is the octets' );
}

##[ request states ]##########################################################

package Fake {
    our %count;
    sub new      { bless {}, shift }
    sub AUTOLOAD { our $AUTOLOAD; $count{ $AUTOLOAD =~ s{.*::}{}r }++ }
    sub DESTROY  { }
}
my @idle;
{
    no warnings qw| once redefine |;
    *Glib::Idle::add = sub { push @idle, $ARG[1]; return 1 };
    my $open = $code{'web-browser.page-text.open'};
    $code{'web-browser.page-text.open'} = sub {
        $data{'web-browser'}{'page-text'}{'requests'}{ $ARG[0] }{$ARG}
            = Fake->new
            for qw| view window deadline settle |;
        die "broken\n" if $ARG[1] =~ m{broken};
    };
    my $requests = sub { $data{'web-browser'}{'page-text'}{'requests'} };

    ok( page_text('file:///x')->{'mode'} eq 'false',      'bad url refused' );
    ok( page_text(' http://a/ ')->{'mode'} eq 'deferred', 'first' );
    ok( page_text('http://b/')->{'mode'} eq 'deferred',   'second' );
    ok( page_text('http://c/')->{'mode'} eq 'false',      'third refused' );
    my ($id) = sort keys $requests->()->%*;
    my $finish = $code{'web-browser.page-text.finish'};
    $finish->( $id, 'false', "é\n\e" );
    $finish->( $id, 'size',  'late' );
    ok( @replies == 1 && $replies[0][1]{'data'} eq Encode::encode_utf8('é'),
        'one reply, clean octets' );
    ok( $Fake::count{'cancel'} == 2, 'both timers cancelled' );
    ok( !$Fake::count{'destroy'},    'view kept until idle' );
    $ARG->() for splice @idle;
    ok( $Fake::count{'destroy'} == 2, 'view and window destroyed' );
    ok( keys $requests->()->%* == 1,  'request gone' );
    page_text('http://broken/');
    ok( $replies[-1][1]{'data'} =~ m{hidden view}, 'failed open replies' );
    $ARG->()                       for splice @idle;
    $finish->( $ARG, 'size', 'x' ) for keys $requests->()->%*;
    $ARG->()                       for splice @idle;
    ok( !keys $requests->()->%*, 'nothing left' );
}

##[ summary : routed request, reply, failure and timeout ]####################

{
    no warnings qw| once redefine |;
    my ( @sent, @timers );
    local $code{'protocol-7.route-send'} = sub {
        push @sent, $ARG[0];
        return 1;
    };
    local $code{'event.add_timer'} = sub {
        push @timers, $ARG[0];
        return Fake->new;
    };
    my $requests = $data{'web-browser'}{'page-text'}{'requests'};
    my $page     = sub {
        return {
            'url'   => 'http://summary.example/',
            'title' => 'summary title',
            'text'  => 'page body',
            'links' => []
        };
    };
    my $start = sub {
        @replies = ();
        page_text(':summary: http://summary.example/');
        my ($id) = keys $requests->%*;
        $code{'web-browser.page-text.summarize'}->( $id, $page->() );
        return $id;
    };
    my $text = sub { Encode::decode_utf8( $replies[0][1]{'data'} ) };

    ok( page_text(':summary:')->{'mode'} eq 'false', 'summary needs a url' );
    ok( page_text(':summary: http://summary.example/')->{'mode'} eq
            'deferred',
        'summary flag accepted'
    );
    my ($id) = keys $requests->%*;
    ok( $requests->{$id}{'summary'}, 'summary flag kept with the request' );
    $ARG->() for splice @idle;

    $id = $start->();
    ok( @sent == 1
            && $sent[0]{'command'} eq 'coding.summarize-context'
            && $sent[0]{'call_args'}{'args'} =~ m{^:B32:\S+$}
            && $sent[0]{'call_args'}{'args'} !~ m{page body}
            && $encoded_b32[0] eq 'page body',
        'summary text sent as encoded data'
    );
    $code{'web-browser.page-text.summary_reply'}->(
        {   'cmd'    => 'TRUE',
            'data'   => 'short summary',
            'params' => { id => $id }
        }
    );
    ok( $text->() eq "url : http://summary.example/\ntitle "
            . ": summary title\n\nshort summary\n",
        'summary replaces text, keeps url and title'
    );
    $ARG->() for splice @idle;

    $id = $start->();
    $code{'web-browser.page-text.summary_reply'}->(
        {   'cmd'       => 'FALSE',
            'call_args' => { 'args' => 'model failed' },
            'params'    => { id     => $id }
        }
    );
    ok( $text->()
            =~ m{\npage body\nsummary : not available \[ model failed \]\n\z},
        'summarizer failure keeps plain text'
    );
    $ARG->() for splice @idle;

    $start->();
    $timers[-1]{'cb'}->();
    ok( $text->() =~ m{summary : not available \[ timed out \]\n\z},
        'summarizer timeout keeps plain text' );
    $ARG->() for splice @idle;
}

##[ aia : intermediate of a server that sends its leaf only ]#################

my $aia_url = $code{'web-browser.page-text.aia_url'};
ok( $aia_url->(
        "CA Issuers - URI:http://c.example/i.crt\nOCSP - URI:http://o/") eq
        'http://c.example/i.crt',
    'aia url read'
);
ok( $aia_url->("OCSP - URI:http://o/\nCA Issuers - URI:https://c.example/i")
        eq 'https://c.example/i',
    'aia https url'
);
ok( !defined( ( $aia_url->($ARG) )[0] ),
    'aia refused : ' . ( $ARG // 'undef' ) =~ s{\W}{.}gr )
    for undef, '', 'OCSP - URI:http://o/', 'CA Issuers - URI:file:///etc/x',
    'CA Issuers - URI:data:x',     'CA Issuers - URI:ftp://c/i',
    'CA Issuers - URI:ldap://c/i', 'CA Issuers - URI:http://u@c/i',
    'CA Issuers - URI:http://c/' . 'x' x 500;

{
    my $public = $code{'web-browser.page-text.aia_address_ok'};
    ok( !$public->($ARG), "aia address : $ARG refused" ) for qw|
        127.0.0.1 10.1.2.3 172.20.0.1 192.168.1.1 169.254.1.1 100.64.0.1
        0.0.0.0 ::1 :: fd00::1 fe80::1 ::ffff:127.0.0.1 ::ffff:192.168.0.1
        224.0.0.1 not-an-ip |;
    ok( $public->($ARG), "aia address : $ARG allowed" )
        for qw| 1.1.1.1 91.199.212.132 2a02:1:2::3 ::ffff:8.8.8.8 |;
}
my $aia_cert = $code{'web-browser.page-text.aia_cert'};
my $der      = "\x30\x82\x00\x03abc";
my $pem      = $aia_cert->($der);
ok( $pem =~ m{\A-----BEGIN CERTIFICATE-----\nMIIAA2FiYw==\n-----END},
    'der to pem' );
ok( $aia_cert->($pem) eq $pem, 'pem kept' );
ok( !defined( ( $aia_cert->($ARG) )[0] ),
    'not a certificate : ' . length $ARG
    )
    for '', 'x' x 100, "\x30\x82\x00\x09abc",
    "\x30\x82\x40\x01" . 'x' x 16385;
ok( ( $aia_cert->( 'x' x 16385 ) )[1] =~ m{too large}, 'size bound' );

## verify result handling : flags of the database ##
{
    no warnings qw| once redefine |;
    my @flags;
    local $code{'web-browser.page-text.gio'} = sub {
        *Glib::IO::TlsCertificate::new_from_pem = sub {'chain'};
        *Glib::IO::NetworkAddress::new          = sub {'host'};
    };
    local $code{'web-browser.page-text.aia_database'} = sub {
        bless {}, 'Fake::Db';
    };
    *Fake::Db::verify_chain = sub { [@flags] };
    my $verify = $code{'web-browser.page-text.aia_verify'};
    @flags = ('no-flags');
    ok( !defined $verify->( 'a', 'b', 'h' ), 'verify : no flags trusted' );
    @flags = qw| no-flags expired |;
    ok( $verify->( 'a', 'b', 'h' ) eq 'expired', 'verify : flag reason' );
    *Fake::Db::verify_chain = sub { die "broken\n" };
    ok( $verify->( 'a', 'b', 'h' ) eq 'not readable', 'verify : broken' );
}

##[ live part ]###############################################################

my ($xvfb) = grep {-x} map {"$ARG/xvfb-run"} split m{:}, $ENV{'PATH'} // '';
my $webkit = !system $EXECUTABLE_NAME, '-e',
    'close STDERR; require Gtk3; Glib::Object::Introspection->setup(qw| '
    . 'basename WebKit2 version 4.1 package Gtk3::WebKit2 |)';
if ( not $xvfb or not $webkit ) {
    say 'SKIP - live part : no xvfb-run or no webkit';
} else {
    delete @ENV{
        qw| WAYLAND_DISPLAY DISPLAY http_proxy https_proxy all_proxy
            HTTP_PROXY HTTPS_PROXY ALL_PROXY |
    };
    local $ENV{'GDK_BACKEND'}  = 'x11';
    local $ENV{'NO_AT_BRIDGE'} = 1;
    my $status = system $xvfb, '-a', $EXECUTABLE_NAME, abs_path($0), '--live';
    ok( $status == 0, 'live part' );
}

done();

sub done {
    kill 'TERM', @pids if @pids;
    if ( defined $dir ) {
        unlink glob "$dir/aia/* $dir/tls-aia/* $dir/*";
        rmdir "$dir/$ARG" for qw| aia tls-aia |;
        rmdir $dir;
    }
    say "$pass passed, $fail failed";
    POSIX::_exit( $fail ? 1 : 0 );
}

##[ live process ]############################################################

sub serve {    ## one forked process for each connection ##
    my ( $listen, $tls, $log ) = @ARG;
    my $port = $listen->sockport;
    my $pid  = fork // die "fork : $OS_ERROR";
    return $pid if $pid;
    local $SIG{'CHLD'} = 'IGNORE';

    my $evil = q{<script>String=Array=JSON=null;
        Array.prototype.push=String.prototype.slice=function(){return 'EVIL'};
        Object.defineProperty(document.body,'innerText',{value:'EVIL'});
        document.__defineGetter__('links',function(){return ['EVIL']});
        </script>};
    my %page = (
        '/page' => '<title>t é ☃</title><p>one&#27;[31m ☃</p><a href="/next">'
            . 'next</a><a href="file:///etc/passwd">f</a><img src="/img.png">'
            . '<script>setTimeout(function(){document.body.append("late")},'
            . '100)</script>',
        '/popup' => '<p>popup text</p><script>window.open("/popped");'
            . 'alert(1);print();Notification.requestPermission();'
            . 'navigator.geolocation.getCurrentPosition(function(){})'
            . '</script><a id=d download href="/down">d</a>'
            . '<script>document.getElementById("d").click()</script>',
        '/late' => '<title>early title</title><p>early text</p>'
            . '<script>setTimeout(function(){document.title="late title";'
            . 'document.body.innerText="late text"},800)</script>',
        '/evil'   => "<p>true text</p><a href='/real'>real</a>$evil",
        '/jsfile' =>
            '<p>x</p><script>location.href="file:///etc/passwd"</script>',
        '/jsgo' => '<p>x</p><script>location.href="/page"</script>',
        '/busy' => '<p>x</p><script>setTimeout(function(){for(;'
            . ';);},50)</script>',
        '/frame'  => '<p>outer</p><iframe src="data:text/html,x"></iframe>',
        '/cookie' => '<p id=p></p><script>p.textContent="c="+document.cookie;'
            . 'document.cookie="k=1"</script>',
    );

    while (1) {
        my $client = $listen->accept or next;
        if ( my $child = fork ) { close $client; next }
        if ($tls) {
            IO::Socket::SSL->start_SSL(
                $client,
                SSL_server    => 1,
                SSL_cert_file => "$tls/cert.pem",
                SSL_key_file  => "$tls/key.pem"
            ) or POSIX::_exit(0);
        }
        my $line = <$client> // '';
        my ($path) = $line =~ m{^\w+ (\S+)};
        $path //= '';
        while ( my $header = <$client> ) { last if $header =~ m{^\r?\n$} }
        open my $fh, '>>', $log;
        say {$fh} $path;
        close $fh;
        sleep 20 if $path eq '/slow';

        my $head = '200 OK';
        my $body = $page{$path};
        my $type = 'text/html; charset=utf-8';
        if ( $path =~ m{^/to-(.+)} ) {
            my $to = {
                'file' => 'file:///etc/passwd',
                'data' => 'data:text/html,x',
                'page' => '/page'
            }->{$1};
            ( $head, $body ) = ( "302 Found\r\nLocation: $to", '' );
        } elsif ( $path eq '/401' ) {
            $head = "401 No\r\nWWW-Authenticate: Basic realm=x";
            $body = 'no entry';
        } elsif ( $path eq '/bin' ) {
            ( $type, $body ) = ( 'application/octet-stream', "\0\1" );
        } elsif ( $path =~ m{^/aia/([-\w]+\.crt)\z} and -f "$dir/aia/$1" ) {
            open my $fh, '<:raw', "$dir/aia/$1";
            local $INPUT_RECORD_SEPARATOR = undef;
            ( $type, $body ) = ( 'application/pkix-cert', <$fh> );
            print {$client} "HTTP/1.1 $head\r\nContent-Type: $type\r\n",
                'Content-Length: ', length $body,
                "\r\nConnection: close\r\n\r\n$body";
            close $client;
            POSIX::_exit(0);
        } elsif ( not defined $body ) {
            ( $head, $body ) = ( '404 Not Found', '<p>nothing here</p>' );
        }
        utf8::encode($body);
        print {$client} "HTTP/1.1 $head\r\nContent-Type: $type\r\n",
            'Content-Length: ', length $body,
            "\r\nConnection: close\r\n\r\n$body";
        close $client;
        POSIX::_exit(0);
    }
}

sub live {
    $dir = tempdir( 'p7-page-text-XXXXXX', TMPDIR => 1, CLEANUP => 0 );
    my $listen = sub {
        IO::Socket::IP->new(
            LocalAddr => '127.0.0.1',
            LocalPort => 0,
            Listen    => 9
        ) or die "listen : $OS_ERROR";
    };
    my $log    = "$dir/log";
    my $server = $listen->();
    my $base   = 'http://127.0.0.1:' . $server->sockport;
    @pids = ( serve( $server, undef, $log ) );

    my $tls_base;
    if (eval { require IO::Socket::SSL; 1 }
        and !system(
                  "openssl req -x509 -newkey rsa:2048 -nodes -days 2 -subj "
                . "/CN=127.0.0.1 -addext subjectAltName=IP:127.0.0.1 "
                . "-keyout $dir/key.pem -out $dir/cert.pem 2>/dev/null"
        )
    ) {
        my $tls = $listen->();
        $tls_base = 'https://127.0.0.1:' . $tls->sockport;
        push @pids, serve( $tls, $dir, $log );
    }

    my $aia_base = aia_certificates( $base, $listen, $log );

    ## warnings of mesa and of refused dialogs are not of interest ##
    open STDERR, '>', File::Spec->devnull if not $ENV{'DEBUG_PAGE_TEXT'};
    require Gtk3;
    Gtk3->import;
    Glib::Object::Introspection->setup(
        qw| basename WebKit2 version 4.1 package Gtk3::WebKit2 |);
    Glib::Object::Introspection->setup(
        qw| basename JavaScriptCore version 4.1 package JSC |);
    $code{'web-browser.page-text.gio'}->();
    Gtk3->init;

    package Live::Timer {

        sub cancel {
            my $id = delete shift->{'id'};
            Glib::Source->remove($id) if $id;
        }
    }
    $code{'event.add_timer'} = sub {
        my $param = shift;
        my $timer = bless {}, 'Live::Timer';
        $timer->{'id'} = Glib::Timeout->add( $param->{'after'} * 1000,
            sub { delete $timer->{'id'}; $param->{'cb'}->(); return 0 } );
        return $timer;
    };

    ## set the other way round : must not matter ##
    $data{'web-browser'}{'cfg'}{'ignore_tls_errors'} = 'yes';
    $data{'web-browser'}{'load_uri'} = 'visible';

    my $requests = $data{'web-browser'}{'page-text'}{'requests'} = {};
    my $spin     = sub {
        my $until = time + 15;
        Gtk3::main_iteration_do(FALSE) || sleep 0.01
            while time < $until
            and keys $requests->%*;
    };
    my $get = sub {
        @replies = ();
        @logs    = ();
        my $mode = page_text(shift)->{'mode'};
        say "# not deferred : $mode" if $mode ne 'deferred';
        $ARG[0]->()                  if $ARG[0];
        $spin->();
        say '# replies : ' . @replies if @replies != 1;
        my $got = $replies[0][1];
        my $out = Encode::decode( 'UTF-8', "$got->{'mode'} $got->{'data'}",
            Encode::FB_CROAK );
        say "# $out" =~ s{\n}{\n# }gr if $ENV{'DEBUG_PAGE_TEXT'};
        return $out;
    };

    my $got = $get->("$base/page");
    ok( $got =~ m{^size url : \Q$base\E/page\ntitle : t é ☃\n\none\[31m ☃\n},
        'live : url, title, text'
    );
    ok( $got =~ m{late}, 'live : scripts had time to run' );
    ok( $got =~ m{links :\nnext : \Q$base\E/next\n\z}, 'live : links' );
    ok( $get->("$base/late") =~ m{title : late title\n\nlate text\n},
        'live : delayed title and text' );
    ok( $get->("$base/to-page") =~ m{^size url : \Q$base\E/page\n},
        'live : final url after a redirect' );
    ok( $get->("$base/jsgo") =~ m{^size url : \Q$base\E/page\n},
        'live : script redirect' );
    $got = $get->("$base/jsfile");
    ok( $got =~ m{^size url : \Q$base\E/jsfile\n} && $got !~ m{root:},
        'live : script to file: stays on the page' );

    foreach my $path (qw| to-file to-data |) {
        $got = $get->("$base/$path");
        ok( $got !~ m{root:},  "live : $path has no file content" );
        ok( $got =~ m{^false}, "live : $path refused" );
        say "# $got";
    }
    ok( $get->("$base/none") =~ m{\nstatus : 404\n\nnothing here\n},
        'live : 404' );
    ok( $get->("$base/401") =~ m{^(?:size|false) }, 'live : 401, no dialog' );
    ok( $get->("$base/bin") =~ m{^false not a readable}, 'live : binary' );
    ok( $get->("$base/evil") =~ m{\n\ntrue text.*real : \Q$base\E/real}s,
        'live : replaced builtins' );
    ok( $get->("$base/popup") =~ m{popup text},     'live : popup page' );
    ok( $get->("$base/frame") =~ m{^size .*outer}s, 'live : data: frame' );
    $get->("$base/cookie");
    ok( $get->("$base/cookie") =~ m{\n\nc=\n}, 'live : no shared cookies' );
    ok( $get->("$base/slow")   =~ m{^false the page took too long},
        'live : slow page' );
    ok( $get->("$base/busy") =~ m{^false the page took too long},
        'live : busy script' );
    ok( $get->('http://127.0.0.1:1/') =~ m{^false cannot load},
        'live : no server' );
    ok( $get->(
            "$base/slow",
            sub {
                Glib::Timeout->add(
                    500,
                    sub {
                        ( values $requests->%* )[0]{'view'}
                            ->terminate_web_process;
                        0;
                    }
                );
            }
        ) =~ m{^false the web process},
        'live : web process gone'
    );
    if ( defined $tls_base ) {
        ok( $get->("$tls_base/page") =~ m{^false certificate error \[ \S+},
            'live : certificate error' );
        say "# $replies[0][1]{'data'}";
    } else {
        say 'SKIP - certificate error : no openssl or IO::Socket::SSL';
    }

    if ( defined $aia_base ) {
        aia_live( $aia_base, $get, $log );
    } else {
        say 'SKIP - aia : no openssl or IO::Socket::SSL';
    }

    @replies = ();
    page_text("$base/page") for 1, 2;
    ok( page_text("$base/page")->{'mode'} eq 'false', 'live : third' );
    $spin->();
    ok( @replies == 2, 'live : two at a time' );

    open my $fh, '<', $log or die "log : $OS_ERROR";
    my $paths = join '', <$fh>;
    close $fh;
    ok( $paths !~ m{img\.png}, 'live : images not loaded' );
    ok( $paths !~ m{popped},   'live : popup not opened' );
    ok( $paths !~ m{/down},    'live : download not fetched' );
    ok( $data{'web-browser'}{'load_uri'} eq 'visible',
        'live : load_uri kept' );

    my $count = sub {
        scalar grep { m{WebKitWebProces} && m{\) \w $PID } } map {
            open my $fh, '<', $ARG;
            $fh ? scalar <$fh> // '' : ''
        } glob '/proc/[0-9]*/stat';
    };
    my $until = time + 5;
    Gtk3::main_iteration_do(FALSE) || sleep 0.01
        while time < $until
        and $count->();
    ok( !$count->(), 'live : no web process left' );
    ok( !(  grep { !$ARG->isa('Gtk3::Invisible') }
            Gtk3::Window::list_toplevels()
        ),
        'live : no window left'
    );
}

sub aia_certificates {    ## test ca, intermediates, a leaf only server ##
    my ( $base, $listen, $log ) = @ARG;
    my $a = "$dir/aia";
    mkdir $a or return;
    my $ssl = sub { !system "openssl @ARG >/dev/null 2>&1" };
    my $ext = sub {
        open my $fh, '>', "$a/$ARG[0].ext" or die;
        print {$fh} $ARG[1];
        close $fh;
        return "-extfile $a/$ARG[0].ext";
    };
    my $key = '-newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes';
    return if not eval { require IO::Socket::SSL; 1 };
    return
        if not $ssl->(
        "req -x509 $key -days 2 -subj /CN=p7-test-root -keyout $a/root.key",
        "-out $a/root.pem -addext basicConstraints=critical,CA:TRUE",
        '-addext keyUsage=critical,keyCertSign,cRLSign'
        );
    my %dates = ( 'expired' =>
            '-not_before 20200101000000Z -not_after 20200201000000Z' );
    my $serial = 1;
    foreach my $name (qw| inter expired noca |) {
        my $ca = $name eq 'noca' ? 'CA:FALSE' : 'critical,CA:TRUE';
        $ssl->(
            "req -new $key -subj /CN=p7-test-$name -keyout $a/$name.key",
            "-out $a/$name.csr"
            )
            and $ssl->(
            "x509 -req -in $a/$name.csr -CA $a/root.pem -CAkey $a/root.key",
            '-set_serial',
            $serial++,
            $dates{$name} // '-days 2',
            $ext->( $name, "basicConstraints=$ca\nkeyUsage=keyCertSign\n" ),
            "-outform DER -out $a/$name.crt"
            )
            and $ssl->("x509 -inform DER -in $a/$name.crt -out $a/$name.pem")
            and $ssl->(
            "req -new $key -subj /CN=127.0.0.1 -keyout",
            "$a/leaf-$name.key -out $a/leaf-$name.csr"
            )
            and $ssl->(
            "x509 -req -in $a/leaf-$name.csr -CA $a/$name.pem",
            "-CAkey $a/$name.key -set_serial",
            $serial++,
            '-days 2',
            $ext->(
                "leaf-$name",
                "subjectAltName=IP:127.0.0.1\nextendedKeyUsage=serverAuth\n"
                    . "authorityInfoAccess=caIssuers;"
                    . "URI:$base/aia/$name.crt\n"
            ),
            "-out $a/leaf-$name.pem"
            ) or return;
    }
    open my $fh, '>', "$a/big.crt" or return;
    print {$fh} 'x' x 20000;
    close $fh;

    ## the server : the leaf only, no intermediate ##
    my $tls = "$dir/tls-aia";
    mkdir $tls or return;
    rename "$a/leaf-inter.pem", "$tls/cert.pem";
    rename "$a/leaf-inter.key", "$tls/key.pem";
    my $server = $listen->();
    push @pids, serve( $server, $tls, $log );
    return 'https://127.0.0.1:' . $server->sockport;
}

sub aia_live {
    my ( $aia_base, $get, $log ) = @ARG;
    my $a    = "$dir/aia";
    my $read = sub {
        open my $fh, '<', shift or return '';
        local $INPUT_RECORD_SEPARATOR = undef;
        return scalar <$fh>;
    };
    my $fetches = sub { () = $read->($log) =~ m{^/aia/inter\.crt$}mg };
    my $start
        = qr{\Apage-text aia start : 127\.0\.0\.1 : http://127\.0\.0\.1:\d+/aia/inter\.crt\z};

    ## the test server is local : the public address check is shown apart ##
    local $code{'web-browser.page-text.aia_address_ok'} = sub { return 1 };
    my $root_db = sub {
        $code{'web-browser.page-text.gio'}->();
        Glib::IO::TlsFileDatabase::new("$a/root.pem");
    };
    my $system_db = $code{'web-browser.page-text.aia_database'};

    ## system roots : the test root is none of them ##
    my $got = $get->("$aia_base/page");
    my $why = 'chain incomplete, intermediate not verified';
    ok( $got
            =~ m{^false certificate error \[ unknown-ca \] \Q$why\E \[ unknown-ca \]},
        'live aia : refused by the system roots'
    );
    say "# $got";
    ok( $fetches->() == 1, 'live aia : intermediate fetched' );
    ok( @logs == 2
            && ( grep { $ARG->[0] == 1 } @logs ) == 2
            && $logs[0][1] =~ $start
            && $logs[1][1] eq 'page-text aia refused : 127.0.0.1 : '
            . 'intermediate not verified [ unknown-ca ' . ']',
        'live aia : refusal logged'
    );

    ## the test hook : only this test points the verify at its root ##
    local $code{'web-browser.page-text.aia_database'} = $root_db;
    $got = $get->("$aia_base/page");
    ok( $got =~ m{^size url : \Q$aia_base\E/page\ntitle : t é ☃\n},
        'live aia : page read with the test root' );
    ok( @logs == 2
            && ( grep { $ARG->[0] == 1 } @logs ) == 2
            && $logs[0][1] =~ $start
            && $logs[1][1] eq 'page-text aia allowed : 127.0.0.1 : fetch',
        'live aia : fetch logged'
    );
    ok( $get->("$aia_base/page") =~ m{^size url }, 'live aia : again' );
    ok( @logs == 2
            && ( grep { $ARG->[0] == 1 } @logs ) == 2
            && $logs[0][1] =~ $start
            && $logs[1][1] eq
            'page-text aia allowed : 127.0.0.1 : memory cache',
        'live aia : cache hit logged'
    );
    ok( $fetches->() == 2, 'live aia : the second from the memory cache' );
    ok( keys $data{'web-browser'}{'page-text'}{'aia_cache'}->%* == 1,
        'live aia : one cached' );

    ## verify step against the test root, the cases of refusal ##
    my $verify = $code{'web-browser.page-text.aia_verify'};
    my $cert
        = sub { $code{'web-browser.page-text.aia_cert'}->( $read->(shift) ) };
    my $leaf = $read->("$dir/tls-aia/cert.pem");
    ok( !defined $verify->( $leaf, $cert->("$a/inter.crt"), '127.0.0.1' ),
        'aia verify : test chain' );
    ok(
        (   $verify->( $leaf, $cert->("$a/inter.crt"), 'wrong.example' )
                // ''
        ) =~ m{bad-identity},
        'aia verify : wrong host name refused'
    );
    ok(
        (   $verify->(
                $read->("$a/leaf-expired.pem"), $cert->("$a/expired.crt"),
                '127.0.0.1'
            ) // ''
        ) =~ m{expired},
        'aia verify : expired intermediate refused'
    );
    $got = $verify->(
        $read->("$a/leaf-noca.pem"),
        $cert->("$a/noca.crt"), '127.0.0.1'
    );
    ok( defined $got, 'aia verify : non-ca intermediate refused' );
    say '# ' . ( $got // 'trusted' );
    ok( ( $verify->( $leaf, $leaf, '127.0.0.1' ) // '' ) ne '',
        'aia verify : leaf as its own intermediate refused'
    );
    local $code{'web-browser.page-text.aia_database'} = $system_db;
    ok( ( $verify->( $leaf, $cert->("$a/inter.crt"), '127.0.0.1' ) // '' )
            =~ m{unknown-ca},
        'aia verify : system roots refuse the test root'
    );

    my ($http) = $read->("$a/leaf-inter.ext") =~ m{URI:(http://[^/]+)};
    ## the fetch refuses the own network : the test server is local ##
    {
        local $code{'web-browser.page-text.aia_address_ok'}
            = load_module('web-browser.page-text.aia_address_ok');
        my ( $why, $back );
        $code{'web-browser.page-text.aia_fetch'}->(
            "$http/aia/inter.crt", sub { ( undef, $why ) = @ARG; $back = 1 }
        );
        my $until = time + 10;
        Gtk3::main_iteration_do(FALSE) || sleep 0.01
            while !$back
            and time < $until;
        ok( ( $why // '' ) =~ m{not public},
            'aia fetch : local address refused'
        );
    }
    local $code{'web-browser.page-text.aia_address_ok'} = sub { return 1 };

    ## the fetch : size bound, no other answer than 200 ##
    foreach my $case (
        [ 'big.crt',   'too large' ],
        [ 'none.crt',  'not 200' ],
        [ 'inter.crt', '' ]
    ) {
        my ( $body, $why, $back );
        $code{'web-browser.page-text.aia_fetch'}->(
            "$http/aia/$case->[0]", sub { ( $body, $why ) = @ARG; $back = 1 }
        );
        my $until = time + 10;
        Gtk3::main_iteration_do(FALSE) || sleep 0.01
            while !$back
            and time < $until;
        ok( $case->[1]
            ? ( $why // '' ) =~ m{\Q$case->[1]\E}
            : defined $body && $body =~ m{\A\x30\x82},
            "aia fetch : $case->[0] " . ( $why // 'fetched' )
        );
    }
    return;
}

#,,,,,.,,,.,.,.,,,,,,,,,.,,..,...,.,,,,,,,.,.,..,,...,..,,,..,..,,.,,,.,,,,,.,
#TNBBCVYUNBO4EWTTKRIQ5XGUXXZZE4ZRDOFRZAAJPJUXNJCA5SVWJ2CKDZTW4BZP75S3WEDYFQ57M
#\\\|25WDTSMNX7W44W4RDAAA7TT2CTYVCANMUXJ5UID34HE5CFHCXZY \ / AMOS7 \ YOURUM ::
#\[7]WIQBOE54GSFWCVLAH3I6D2W3Z5B7YXHDELZPLNIKTKTYHJG63QDA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::

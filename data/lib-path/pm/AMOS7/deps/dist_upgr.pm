package AMOS7::deps::dist_upgr;
our $VERSION = qw| AMOS7::deps::dist_upgr-VERSION.PDEJSIQ |;

use strict;
use warnings;
use English;

use Exporter;
use base qw| Exporter |;

use AMOS7::deps::aptlog qw| condense |;

our @EXPORT_OK = qw| run |;

##[ run ]#####################################################################

## action : apt-get action [ default dist-upgrade ]  opts   : emit -> code ref
## receiving one condensed line per call [ default : print to STDOUT ]  sudo
## -> command prefix [ default '' for root, 'sudo ' else ] path -> child PATH
## [ default : the retired shell script's list ]
##
## streaming : every step's raw apt \ dpkg output passes through the
## AMOS7::deps::aptlog condenser line by line and is emitted as produced --
## nothing waits for a step to finish. errors and prompts pass through
## verbatim. returns { ok, failed_step } : failed_step names the step that
## ended the run [ undef on success ]

sub run {
    my $action = shift // qw| dist-upgrade |;
    my $opts   = shift // {};
    $opts = {} if ref $opts ne qw| HASH |;

    my $emit = $opts->{'emit'} // sub { say $_[0] };

    my $ok          = 1;
    my $failed_step = undef;

    ## Non-interactive environment ##
    local $ENV{'DEBIAN_FRONTEND'}          = 'noninteractive';
    local $ENV{'APT_LISTCHANGES_FRONTEND'} = 'none';
    local $ENV{'UCF_FORCE_CONFMISS'}       = 'true';
    local $ENV{'UCF_FORCE_CONFOLD'}        = 'true';
    local $ENV{'PAGER'}                    = '/bin/true';
    local $ENV{'PATH'}                     = $opts->{'path'}
        // qw| /usr/sbin:/usr/bin:/sbin:/bin |;

    ## the non-interactive env travels INSIDE the command line : sudo's ##
    ## env_reset strips caller-set %ENV, and a wiped parent env         ##
    ## [ v7's exec-external ] never reaches this process to begin with  ##
    my $env_prefix
        = 'DEBIAN_FRONTEND=noninteractive APT_LISTCHANGES_FRONTEND=none '
        . 'UCF_FORCE_CONFMISS=true UCF_FORCE_CONFOLD=true '
        . 'PAGER=/bin/true';

    my $sudo = $opts->{'sudo'};
    $sudo = ( $EUID == 0 ) ? '' : 'sudo ' unless defined $sudo;

    my @steps = (
        [   "dpkg recovery",
            "${sudo}$env_prefix dpkg --force-confold --force-confdef "
                . "--force-confmiss --force-overwrite --configure -a"
        ],
        [   "apt-fix install",
            "${sudo}$env_prefix apt-get -fy -o "
                . "Dpkg::Options::=--force-overwrite install"
        ],
        [   "$action (pass 1)",
            "${sudo}$env_prefix apt-get -y -o "
                . "Dpkg::Options::=--force-confold -o "
                . "Dpkg::Options::=--force-confdef -o "
                . "Dpkg::Options::=--force-confmiss $action"
        ],
        [ "pam-auth-update", "${sudo}$env_prefix pam-auth-update --force" ],
        [ "cleanup mediainfo tmp", "rm -rf /var/cache/apt/mediainfo_tmp*" ],
        [ "apt update",            "${sudo}$env_prefix apt-get update" ],
        [   "$action (pass 2)",
            "${sudo}$env_prefix apt-get -fy -o "
                . "Dpkg::Options::=--force-confold -o "
                . "Dpkg::Options::=--force-confdef -o "
                . "Dpkg::Options::=--force-confmiss -o "
                . "Dpkg::Options::=--force-overwrite $action"
        ],
        ## a perl transition is held back by dist-upgrade                  ##
        ## [ zulum, 5.36 -> 5.44, 2026-12-11 ] : install perl when its     ##
        ## candidate is newer, naming every installed lib*-perl so none is ##
        ## dropped on the way                                              ##
        (   $action eq qw| dist-upgrade |
            ? [ "perl transition",
                q{c=$(apt-cache policy perl | awk '/Candidate:/{print $2}'); }
                    . q{i=$(dpkg-query -W -f='${Version}' perl 2>/dev/null); }
                    . q{if [ -n "$c" ] && [ "$c" != "(none)" ] && [ "$c" != "$i" ]; then }
                    . q{kept=$(dpkg-query -W -f='${Package} ${db:Status-Status}\n' 'lib*-perl' }
                    . q{2>/dev/null | awk '$2=="installed"{print $1}'); }
                    . "${sudo}$env_prefix apt-get -y -o "
                    . "Dpkg::Options::=--force-confold -o "
                    . "Dpkg::Options::=--force-confdef -o "
                    . "Dpkg::Options::=--force-overwrite install perl "
                    . "\$kept; "
                    . q{else echo "perl : no transition pending"; fi}
                ]
            : ()
        ),
        [   "clean and autoremove",
            "${sudo}$env_prefix apt-get clean && "
                . "${sudo}$env_prefix apt-get -y --purge autoremove"
        ],
    );

    for my $step (@steps) {
        my ( $name, $cmd ) = @$step;
        $emit->( sprintf ':. %s ..,', $name );

        my $exit = _run_step( "$cmd 2>&1", $emit );

        if ( not defined $exit ) {
            $ok          = 0;
            $failed_step = $name;
            $emit->( sprintf ':. ERROR : %s could not execute', $name );
            last;
        } elsif ( $exit != 0 ) {
            ## Some steps are best-effort ##
            if ( $name =~ m{pam-auth-update|cleanup mediainfo} ) {
                $emit->( sprintf ':. %s failed (non-critical)', $name );
            } elsif ( $name =~ m{\(pass 1\)\z} ) {
                ## pass 1 is repaired, not final : a renamed package that  ##
                ## takes over a file                                       ##
                ## [ libcurl3 -> libcurl4-gnutls, 2026- 12-11 ] stops dpkg ##
                ## -- configure what was unpacked, fix with                ##
                ## --force-overwrite, then pass 2 decides                  ##
                $emit->(
                    sprintf ':. %s failed : repairing, pass 2 decides', $name
                );
                foreach my $repair (
                    [   "dpkg recovery [ after pass 1 ]",
                        "${sudo}$env_prefix dpkg --force-confold "
                            . "--force-confdef --force-confmiss "
                            . "--force-overwrite --configure -a"
                    ],
                    [   "apt-fix install [ after pass 1 ]",
                        "${sudo}$env_prefix apt-get -fy -o "
                            . "Dpkg::Options::=--force-confold -o "
                            . "Dpkg::Options::=--force-confdef -o "
                            . "Dpkg::Options::=--force-overwrite install"
                    ]
                ) {
                    $emit->( sprintf ':. %s ..,', $repair->[0] );
                    my $repair_exit = _run_step( "$repair->[1] 2>&1", $emit );
                    $emit->( sprintf ':. %s failed', $repair->[0] )
                        if not defined $repair_exit or $repair_exit != 0;
                }
            } else {
                $ok          = 0;
                $failed_step = $name;
                $emit->( sprintf ':. ERROR during %s', $name );
                last;
            }
        }
    }

    ## Final cleanup ##
    system("rm -rf /var/cache/apt/mediainfo_tmp* /root/.cpanm");

    return { 'ok' => $ok, 'failed_step' => $failed_step };
}

## one step : shell line in, exit status out -- its output streams through ##
## the condenser, condensed lines emitted as they are produced             ##
sub _run_step {
    my ( $cmd, $emit ) = @_;

    ## a child sharing the terminal may change its modes [ onlcr off ] and ##
    ## not restore them : snapshot before, put back after every step       ##
    my $tty_mode;
    if ( -t STDIN ) {
        $tty_mode = qx{stty -g 2>/dev/null};
        chomp $tty_mode if defined $tty_mode;
        undef $tty_mode if not length( $tty_mode // '' );
    }

    my $pid = open( my $fh, '-|', $cmd );
    if ( not defined $pid ) {
        system( 'stty', $tty_mode ) if defined $tty_mode;
        return undef;
    }

    ## the child may talk in tty progress protocol : status updates        ##
    ## terminated by '\r' [ overwrite-in-place ] -- split on \r as well as ##
    ## \n, skip the blank padding fragments                                ##
    my %state;
    while ( my $chunk = <$fh> ) {
        foreach my $line ( split m{[\r\n]+}, $chunk ) {
            next unless length $line;
            my $result
                = condense( { 'lines' => [$line], 'state' => \%state } );
            $emit->($ARG) for @{ $result->{'data'}->{'lines'} };
        }
    }
    close($fh);
    my $exit = $?;
    system( 'stty', $tty_mode ) if defined $tty_mode;

    ## the dropped-routine-lines summary belongs to this step ##
    my $result
        = condense( { 'lines' => [], 'state' => \%state, 'final' => 1 } );
    $emit->($ARG) for @{ $result->{'data'}->{'lines'} };

    return $exit;
}

1;

#,,,,,,.,,,.,,...,...,...,,..,.,.,.,.,.,.,,.,,.,.,...,...,,,.,..,,.,.,.,,,..,,
#YVZAILXIOIGAMGXO5SIRLUGGFQSJQQIZGHMTJWHLMMTS5WZFDPA7LX7UGLXLR5NF4ILQRQJL7CLSM
#\\\|LR6G23GHAGPDMZJUDSMSQ4IF3UE4NRR2M4LFOR5RKCMZMCUR7TQ \ / AMOS7 \ YOURUM ::
#\[7]GV3VWFJH36HQQHWDF42K5BW3KZSPUUPGQKIGWG5ML5MTPMKKUCDA 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::

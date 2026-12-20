## [:< ##

# name  = viewer.live.handler.io
# descr = wake the shared live drain for every binary source pipe
# param = io event

my $event   = shift;
my $id      = ( $event->w->data // {} )->{'id'} // '';
my $session = <viewer.sessions>->{$id};
if ( not defined $session or not defined $session->{'live-process'} ) {
    $event->w->cancel;    ## nobody reads this pipe any more ##
    return FALSE;
}
return <[viewer.live.drain]>->($id);

0;

#,,,,,,,,,..,,,..,...,...,,,.,,.,,.,,,,,,,..,,.,.,...,...,,,.,,,.,,..,,.,,.,.,
#KQH2C3D74YJPUABZEHQW33AMF3HGGJNKFAU7LUYBQ232ZCTHOAPM4IMYZKQFC4633AZ2A22C7EQEI
#\\\|JN4HW4NPECQZSB2J4ZINVU3CIKW76TNU6WY67M5G2Z4NVYILQDQ \ / AMOS7 \ YOURUM ::
#\[7]4SCBUFDMC3FRW5TKQRXVJPQGUEH2N4OQP436XGVZ5WM6ZNQISWBQ 7  DATA SIGNATURE ::
#:::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::::

use strict;
use warnings;
use Test::More import => [qw(done_testing is plan)];
BEGIN {
    for my $m (
        qw(File::Which HTTP::Request Monoceros Net::EmptyPort Path::Tiny Plack::LWPish)
    ) {
        eval "require $m" or plan skip_all => "cannot find module $m";
    }
}
my $systemctl;
BEGIN {
    $systemctl = File::Which::which('systemctl') or plan skip_all => 'cannot find systemctl';
}
# recognisable identifier for `grep` and Web search
my $id = 'server-starter-test-16-systemd-socket-activation';
use Path::Tiny qw(path);
# Unfortunately, I could not achieve to make this work with temporary files
# in SYSTEMD_UNIT_PATH. So I will just use the standard path instead.
# https://www.freedesktop.org/software/systemd/man/latest/systemd.html#%24SYSTEMD_UNIT_PATH
my $user_dir = path '~/.config/systemd/user';
my $base_dir = path(__FILE__)->parent->parent;
# determine whether we are running after or before "./Build"
my $start_server = $base_dir->child('blib')->exists
    ? sprintf 'env PERL5LIB="%s" "%s"',
        $ENV{PERL5LIB},
        $base_dir->child('blib/script/start_server')->absolute
    : sprintf '"%s" -I "%s" -- "%s"',
        $^X,
        $base_dir->child('lib')->absolute,
        $base_dir->child('script/start_server')->absolute;
my $plackup = $ENV{PERL5LIB}
    ? sprintf 'env PERL5LIB="%s" plackup', $ENV{PERL5LIB}
    : 'plackup';
my $port = Net::EmptyPort::empty_port;
my $target = readpipe "$systemctl --user get-default";
# run a server that obeys the start_server conventions
# to avoid the error "failed to bind to …:Address already in use"
$user_dir->child("$id.service")->spew(<<"...");
[Unit]
Description=$id service
Requires=$id.socket
After=network.target

[Service]
ExecStart=$start_server --port=127.0.0.1:$port -- \\
    $plackup -l 127.0.0.1:$port -s Monoceros --max-workers=1 \\
        -e 'sub {[200, [], [\$ENV{SERVER_STARTER_PORT}]]}'
Type=simple

[Install]
WantedBy=$target
...
$user_dir->child("$id.socket")->spew(<<"...");
[Unit]
Description=$id socket
PartOf=$id.service

[Socket]
ListenStream=127.0.0.1:$port
NoDelay=true
Backlog=128

[Install]
WantedBy=sockets.target
...
system $systemctl, qw(--user enable --now), "$id.socket";
is(
    Plack::LWPish->new->request(
        HTTP::Request->new(GET => "http://127.0.0.1:$port")
    )->content,
    "127.0.0.1:$port=3"
);
done_testing;
END {
    system $systemctl, qw(--user disable --now), "$id.socket";
    $user_dir->child("$id.service")->remove;
    $user_dir->child("$id.socket")->remove;
}

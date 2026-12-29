
#define _GNU_SOURCE

#include <sys/socket.h>
#include <sys/un.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>
#include <errno.h>
#include <time.h>
#include <string.h>

char *src_bmw_b32 = "[BMW_FILE_CHkSUM]";
char *socket_path = "/var/run/.7/UNIX/NIW7OAQ"; // ENV{'PROTOCOL_7_UNIX_PATH'}

/* Stream-locking state for STRM protocol handling */
struct stream_state {
    int locking_enabled;     /* 1 if stream-locking true sent */
    int streaming;           /* 1 if in active STRM stream */
    long expected_bytes;     /* From STRM open <N> */
    long received_bytes;     /* Cumulative from STRM chunks */
};

char* concat(const char *s1, const char *s2)
{
    const size_t len1 = strlen(s1);
    const size_t len2 = strlen(s2);
    int errno;
    char *result = malloc(len1 + len2 + 1 ); // +1 for '\0'
    if( result == NULL ) {
        fprintf( stderr, "< malloc [concat] > %s\n", strerror(errno) );
        exit(4);
    }

    memcpy(result, s1, len1);
    memcpy(result + len1, s2, len2 + 1); // +1 for '\0'
    return result;
}

/* Helper: Read a line from socket until newline */
int read_line(int socket_fd, char *buffer, size_t max_size)
{
    int pos = 0;
    char byte;
    while (pos < max_size - 1) {
        if (recv(socket_fd, &byte, 1, 0) < 1)
            return -1;
        buffer[pos++] = byte;
        if (byte == '\n')
            break;
    }
    buffer[pos] = '\0';
    return pos;
}

/* Helper: Strip trailing newline */
void strip_newline(char *str)
{
    int len = strlen(str);
    if (len > 0 && str[len - 1] == '\n')
        str[len - 1] = '\0';
}

int main( int argc, char * argv[] ) {

    char * auth_str  = '\0';
    char * root_usr  = "root";    // fallback user

    int errno, socket_fd;
    struct sockaddr_un addr;

    char * p7_unix_user      = secure_getenv("PROTOCOL_7_BIN_P7_USER");
    char * protocol_7_socket = secure_getenv("PROTOCOL_7_UNIX_PATH");

    if ( p7_unix_user == NULL )
        p7_unix_user = secure_getenv("USER");  // use regular unix user

    if ( p7_unix_user == NULL )
        p7_unix_user = secure_getenv("LOGNAME"); // next LOGNAME

    if ( p7_unix_user == NULL )
        p7_unix_user = root_usr; // try unix user root as a fallback user

    if ( protocol_7_socket != NULL )
        socket_path = protocol_7_socket;

    char * auth_BIN_P7_USER = concat( "unix-", p7_unix_user );

    if ( argc < 2 ) {
        fprintf( stderr, "\n < usage : %s <command> [args] >\n\n",
            argv[0] );
        exit(2);
    }

    /* options only BEFORE the command word : argv[1] is the command, so
       only it can be an option -- words after it belong to the command
       [ e.g. 'web.auth-issue <user> -ttl <s>' ] */
    for (int i = 1; i < argc && i < 2; i++) {
        if (argv[i][0] == '-') {
           if (argv[i][1] == 'd')
           {
                if (argv[i][2] == 'q') // -dq == checksum only
                    printf( "%s\n", src_bmw_b32 );
                else
                    printf( ":\n: %s.c :. %s .:\n:\n", argv[0], src_bmw_b32 );
                return 0;
           }
           else
           {
                fprintf( stderr,
                  "\n  << option not valid >>  [ -d[q] for BMW checksum ]\n\n"
                );
                return 2;
           }
        }
    }

    /* prepare authentication */
    asprintf( &auth_str, "select unix\nauth %s\n", auth_BIN_P7_USER );

    /* prepare command string */
    int i;

    /* a linebreak inside the command word cannot be helped by multi-line
       mode : refuse [ '+' only covers the arguments ] */
    if ( strpbrk( argv[1], "\r\n" ) != NULL ) {
        fprintf( stderr,
            "<< command word contains a linebreak [ multi-line mode "
            "covers arguments only ] >>\n" );
        return 2;
    }

    /* stdin-body mode [ opt-in ] : a command word ending in '+' reads the
       request body from stdin until EOF [ never decided by isatty ] and
       turns the words after the command into ' key : value' header lines.
       the '+' is stripped before the command goes on the wire. without
       the trailing '+' nothing changes [ single-line or the
       newline-in-argv mode below ]. an empty stdin sends an empty body. */
    int stdin_body_mode = 0;
    size_t cmd_word_len = strlen( argv[1] );
    if ( argv[1][cmd_word_len - 1] == '+' ) {
        if ( cmd_word_len == 1 ) {
            fprintf( stderr,
                "<< command word is only '+' [ nothing to send ] >>\n" );
            return 2;
        }
        argv[1][cmd_word_len - 1] = '\0';    /* strip the '+' */
        stdin_body_mode = 1;
    }

    /* multi-line mode [ src/base.handler.command MULTI-LINE ] : when any
       argument holds a linebreak, the single-line form would split the
       protocol, so the command goes out as '<cmd>+\n' + empty header +
       the arguments as body + '.' line. the body carries the exact string
       single-line mode would put after the command word [ args joined by
       spaces ], so a command reads the same input from $call_args->{'data'}
       as it would from $call_args->{'args'} -- modulo the framing-appended
       trailing newline. body lines made of dots alone get one more '.', the
       parser removes it again. */
    int multiline_mode = 0;
    if ( ! stdin_body_mode )
        for ( i = 2; i < argc; ++i ) {
            if ( strpbrk( argv[i], "\r\n" ) != NULL ) {
                multiline_mode = 1;
                break;
            }
        }

    unsigned char *stdin_body = NULL;   /* '+' mode body read from stdin */
    size_t stdin_body_len = 0;

    if ( stdin_body_mode ) {
        /* header words : 'key=value' -> ' key : value' ; a word without
           '=' [ or holding a linebreak ] would corrupt the framing --
           refused before anything is read */
        for ( i = 2; i < argc; ++i ) {
            if ( strchr( argv[i], '=' ) == NULL ||
                 strpbrk( argv[i], "\r\n" ) != NULL ) {
                fprintf( stderr,
                    "<< header word '%s' refused : multi-line headers "
                    "are 'key=value' on one line >>\n", argv[i] );
                return 2;
            }
        }

        /* read the body from stdin until EOF [ any size, binary-safe up
           to NUL ] */
        size_t body_cap = 4096;
        stdin_body = (unsigned char *) malloc( body_cap );
        if ( stdin_body == NULL ) {
            fprintf( stderr, "< malloc [stdin body] > %s\n",
                strerror(errno) );
            exit(4);
        }
        ssize_t body_read = 0;
        for ( ;; ) {
            if ( stdin_body_len == body_cap ) {    /* full : double it */
                unsigned char *grown = realloc( stdin_body, body_cap * 2 );
                if ( grown == NULL ) {
                    fprintf( stderr, "< realloc [stdin body] > %s\n",
                        strerror(errno) );
                    exit(4);
                }
                stdin_body = grown;
                body_cap *= 2;
            }
            body_read = read( STDIN_FILENO, stdin_body + stdin_body_len,
                              body_cap - stdin_body_len );
            if ( body_read <= 0 )
                break;
            stdin_body_len += body_read;
        }
        if ( body_read < 0 ) {
            fprintf( stderr, "<< stdin read failed : %s >>\n",
                strerror(errno) );
            return 4;
        }
        if ( stdin_body_len > 0 && stdin_body[stdin_body_len - 1] != '\n' ) {
            /* framing wants every body line newline-terminated */
            if ( stdin_body_len == body_cap ) {
                unsigned char *grown = realloc( stdin_body, body_cap * 2 );
                if ( grown == NULL ) {
                    fprintf( stderr, "< realloc [stdin body] > %s\n",
                        strerror(errno) );
                    exit(4);
                }
                stdin_body = grown;
            }
            stdin_body[stdin_body_len++] = '\n';
        }
    }

    /* base covers command '\n' NUL plus the multi-line framing overhead
       [ '+', header-terminating blank line, final newline, ".\n" ] */
    int arglen = 8;
    for ( i = 1; i < argc; ++i ) {
        if ( stdin_body_mode && i > 1 ) {
            /* ' key : value\n' worst case */
            arglen += strlen( argv[i] ) * 2 + 6;
        } else if ( multiline_mode && i > 1 ) {
            /* every body line may gain one stuffing '.' [ worst case ] */
            arglen += strlen( argv[i] ) * 2 + 1;
        } else {
            arglen += strlen( argv[i] ) + 1;
        }
    }
    if ( stdin_body_mode )
        /* every body byte may gain one stuffing '.' [ worst case ] */
        arglen += stdin_body_len * 2 + 4;
    char * cmd_str = (char *) malloc( sizeof(char) * arglen );
    if( cmd_str == NULL ) {
        fprintf( stderr, "< malloc [argv] > %s\n", strerror(errno) );
        exit(4);
    }

    if ( stdin_body_mode ) {
        sprintf( cmd_str, "%s+\n", argv[1] );
        char *wp = cmd_str + strlen( cmd_str );
        for ( i = 2; i < argc; ++i ) {
            const char *eq = strchr( argv[i], '=' );
            *wp++ = ' ';
            for ( const char *p = argv[i]; p < eq; p++ )
                *wp++ = *p;                     /* key */
            *wp++ = ' ';
            *wp++ = ':';
            *wp++ = ' ';
            for ( const char *p = eq + 1; *p; p++ )
                *wp++ = *p;                     /* value */
            *wp++ = '\n';
        }
        *wp++ = '\n';           /* header \ body separator line */
        int at_line_start = 1;
        for ( size_t b = 0; b < stdin_body_len; b++ ) {
            unsigned char c = stdin_body[b];
            if ( at_line_start && c == '.' ) {
                /* stuff only a line made of dots alone [ the parser
                   drops one dot from such lines ] */
                size_t q = b;
                while ( q < stdin_body_len && stdin_body[q] == '.' )
                    q++;
                if ( q == stdin_body_len || stdin_body[q] == '\n' )
                    *wp++ = '.';
            }
            *wp++ = c;
            at_line_start = ( c == '\n' );
        }
        strcpy( wp, ".\n" );       /* packet terminator line */
        free( stdin_body );
    } else if ( multiline_mode ) {
        int at_line_start = 1;
        sprintf( cmd_str, "%s+\n\n", argv[1] );
        char *wp = cmd_str + strlen( cmd_str );
        for ( i = 2; i < argc; ++i ) {
            if ( i > 2 ) {
                *wp++ = ' ';
                at_line_start = 0;
            }
            for ( const char *p = argv[i]; *p; p++ ) {
                if ( at_line_start && *p == '.' ) {
                    /* stuff only a line made of dots alone [ the parser
                       drops one dot from such lines ] : the line ends in
                       this argument, a later one would add a space */
                    const char *q = p;
                    while ( *q == '.' )
                        q++;
                    if ( *q == '\n' || ( *q == '\0' && i == argc - 1 ) )
                        *wp++ = '.';
                }
                *wp++ = *p;
                at_line_start = ( *p == '\n' );
            }
        }
        if ( ! at_line_start )
            *wp++ = '\n';           /* terminate last body line */
        strcpy( wp, ".\n" );       /* packet terminator line */
    } else {
        strcpy( cmd_str, argv[1] );
        for ( i = 2; i < argc; ++i ) {
            strcat( cmd_str, " " );
            strcat( cmd_str, argv[i] );
        }
        strcat( cmd_str, "\n" );
    }

    /* prepare socket */
    if ( ( socket_fd = socket( AF_UNIX, SOCK_STREAM, 0 ) ) == -1 ) {
        perror("<< socket error >>");
        return 3;
    }

    /* prepare unix socket path */
    memset( &addr, 0, sizeof(addr) );
    addr.sun_family = AF_UNIX;
    strncpy( addr.sun_path, socket_path, sizeof( addr.sun_path ) - 1 );

    /* connect to socket */
    if (connect(socket_fd, ( struct sockaddr * ) & addr, sizeof(addr)) == -1)
    {
        fprintf( stderr, "<< connection not successful : %s [unix:%s] >>\n",
                strerror(errno), socket_path );
        return 3;
    }

    /* authenticate to protocol-7 cube */
    write( socket_fd, auth_str, strlen(auth_str) );
    free(auth_BIN_P7_USER);
    unsigned int line = 0;
    int result;
    char byte = ' ';
    while ( line <= 2 ) {   // 3 lines expected

        result = recv( socket_fd, &byte, 1, 0 );

        if ( result < 0 ) {
            fprintf( stderr,
                "<< error during authentication sequence : %s >>\n",
                strerror(errno)
            );
            return 4;
        } else if ( byte == '\n' ) {
            line++;
        }

        if ( line == 2 && byte == 'O' ) {  // AUTH_ERR[O]R in third reply line
            fprintf( stderr,
                "<< authentication not successful [ user '%s' ] >>\n",
                p7_unix_user );
            return 3;
        }
    }

    /* Stream-locking state initialization */
    struct stream_state stream = {0, 0, 0, 0};
    stream.locking_enabled = 1;  /* p7c always uses locked mode for STRM safety */

    /* no link-upgrade here : p7c talks to cube over the unix socket only,
       kernel-protected [ peer creds ] -- encryption is for tcp links
       [ p-7-r ] */

    /* Send select-strm-mode first and read its response */
    write( socket_fd, "select-strm-mode locked\n", 24 );

    /* Read select-strm-mode response - should be TRUE */
    char strm_response_line[256] = {0};
    if (read_line(socket_fd, strm_response_line, sizeof(strm_response_line)) < 0) {
        fprintf(stderr, "error reading strm-mode response\n");
        close(socket_fd);
        return 4;
    }
    if (strncmp(strm_response_line, "TRUE", 4) != 0) {
        fprintf(stderr, "strm-mode not accepted: %s\n", strm_response_line);
        /* Continue anyway - not fatal */
    }
    if (getenv("DEBUG"))
        fprintf(stderr, "[select-strm-mode locked] accepted\n");

    /* interactive marker [ brief 116 ] : only when stdin AND stdout are a
       terminal -- a person typing. scripts, cron, pipes send nothing and
       stay readers. cube keeps it only for a user session of the AMOS user.
       an old cube answers FALSE : read and ignored */
    if ( isatty(STDIN_FILENO) && isatty(STDOUT_FILENO) ) {
        write( socket_fd, "select-strm-mode interactive\n", 29 );
        char interactive_line[256] = {0};
        if (read_line(socket_fd, interactive_line,
                      sizeof(interactive_line)) < 0) {
            fprintf(stderr, "error reading interactive marker response\n");
            close(socket_fd);
            return 4;
        }
        if (getenv("DEBUG"))
            fprintf(stderr, "[select-strm-mode interactive] %s\n",
                    interactive_line);
    }

    /* send protocol-7 command string to socket */
    write( socket_fd, cmd_str, strlen(cmd_str) );
    free(cmd_str);

    char reply_type[13]   = "\0";
    char size_str_buf[24] = "\0";
    char strm_arg_buf[64] = "\0";  /* For STRM open/close args */

    int output_bytes  = 0;
    int skip_this_one = 0;
    int continue_read = 1;
    int close_at_lf   = 1;
    int reading_size  = 0;
    int reading_strm_arg = 0;  /* 1 if parsing STRM argument */
    long count_to_read = -1;    // Byte count (SIZE mode) or char count (CHRSIZE mode)
    int space_seen = 0;
    int utf8_char_count = 0;    // Track UTF-8 characters read (CHRSIZE mode only)
    int bytes_read = 0;         // Track raw bytes read
    int line_escape_pending = 0; /* TRUE \\ FALSE line : a backslash waits for its next byte */
    while ( continue_read ) {
        result = recv( socket_fd, &byte, 1, MSG_WAITALL );
        if ( result < 1 ) {
            continue_read = 0;
        } else {
            if( space_seen == 0 && strlen(reply_type) < 9 ) {
                size_t rtype_len = strlen( reply_type );
                if ( byte == ' ' ) {
                    space_seen = 1;
                    reply_type[rtype_len] = '\0';
                }
                else {
                    reply_type[rtype_len] = byte;
                }

            } else if ( space_seen ) {

                if ( output_bytes == 0 ) {
                    if ( strcmp( reply_type, "TRUE" ) == 0 ||
                         strcmp( reply_type, "FALSE" ) == 0 )
                        output_bytes = 1;

                    int is_strm_response = ( strcmp( reply_type, "STRM" ) == 0 );
                    int is_size_response = ( strcmp( reply_type, "SIZE" ) == 0 ||
                                             strcmp( reply_type, "CHRSIZE" ) == 0 );

                    /* STRM protocol handling */
                    if ( is_strm_response && stream.locking_enabled ) {
                        size_t arg_len = strlen(strm_arg_buf);

                        if ( arg_len > 60 ) {
                            fprintf( stderr,
                                "<< STRM reply error : argument overflow >>\n"
                            );
                            return 20;
                        }

                        if ( reading_strm_arg == 0 )
                            reading_strm_arg = 1;

                        if ( byte == '\n' ) {
                            strm_arg_buf[arg_len] = '\0';

                            /* Parse STRM argument: "open <bytes>", "open" (unbounded),
                               "<chunk_size>", or "close" */
                            if ( strncmp(strm_arg_buf, "open ", 5) == 0 ) {
                                stream.expected_bytes = atol(strm_arg_buf + 5);
                                stream.streaming = 1;
                                stream.received_bytes = 0;
                                close_at_lf = 0;
                                /* Reset state to parse next STRM header fresh */
                                memset(reply_type, 0, sizeof(reply_type));
                                space_seen = 0;
                            } else if ( strcmp(strm_arg_buf, "open") == 0 ) {
                                /* Unbounded stream: no declared total */
                                stream.expected_bytes = -1;
                                stream.streaming = 1;
                                stream.received_bytes = 0;
                                close_at_lf = 0;
                                memset(reply_type, 0, sizeof(reply_type));
                                space_seen = 0;
                            } else if ( strcmp(strm_arg_buf, "close") == 0 ) {
                                /* Validate and exit (skip check for unbounded streams) */
                                if ( stream.expected_bytes != -1 &&
                                     stream.received_bytes != stream.expected_bytes ) {
                                    fprintf(stderr, "[STRM] ERROR: incomplete stream %ld/%ld bytes\n",
                                        stream.received_bytes, stream.expected_bytes);
                                    return 1;
                                }
                                if (getenv("DEBUG"))
                                    fprintf(stderr, "[STRM] stream closed: %ld bytes received\n",
                                        stream.received_bytes);
                                continue_read = 0;
                            } else {
                                /* chunk_size for data packet */
                                count_to_read = atol(strm_arg_buf);
                                bytes_read = 0;
                                output_bytes = 1;
                                skip_this_one = 1;  /* Skip the newline after size */
                            }

                            reading_strm_arg = 0;
                            memset(strm_arg_buf, 0, sizeof(strm_arg_buf));
                        } else {
                            strm_arg_buf[arg_len] = byte;
                        }
                    }

                    if ( reading_size || is_size_response ) {
                        size_t sizes_len = strlen(size_str_buf);

                        if ( sizes_len > 20 ) {
                            fprintf( stderr,
                                "<< SIZE/CHRSIZE reply error : numeric overflow >>\n"
                            );
                            return 20;
                        }

                        if ( reading_size == 0 )
                             reading_size = 1;

                        if( byte == '\n' ) {
                            size_str_buf[sizes_len] = '\0';
                            count_to_read = atoi(size_str_buf);
                            close_at_lf  = 0;
                            reading_size = 0;
                            utf8_char_count = 0;  // Reset counters
                            bytes_read = 0;
                            // SIZE/OCTETS 00000
                            if( count_to_read == 0 )
                                continue_read = 0;
                            else {
                                output_bytes = 1;
                                skip_this_one = 1; // endline from SIZE/OCTETS reply
                            }
                        }
                        else {
                            size_str_buf[sizes_len] = byte;
                        }
                    }
                }

                if ( continue_read && output_bytes ) {

                    if ( skip_this_one )
                        skip_this_one = 0;
                    else {
                        /*  writing payload-data to stdout  */
                        if ( count_to_read == -1 && close_at_lf &&
                             ( strcmp( reply_type, "TRUE" ) == 0 ||
                               strcmp( reply_type, "FALSE" ) == 0 ) ) {
                            /* TRUE \ FALSE line : base.stream.emit escapes a
                               newline as '\\' 'n' to keep the reply one line,
                               print it as a line break like a multi-line
                               reply. SIZE \ CHRSIZE \ STRM bytes never pass
                               here [ count_to_read > -1 ], binary stays raw */
                            if ( line_escape_pending ) {
                                line_escape_pending = 0;
                                if ( byte == 'n' )
                                    write( STDOUT_FILENO, "\n", 1 );
                                else {
                                    write( STDOUT_FILENO, "\\", 1 );
                                    write( STDOUT_FILENO, &byte, result );
                                }
                            } else if ( byte == '\\' )
                                line_escape_pending = 1;
                            else
                                write( STDOUT_FILENO, &byte, result );
                        } else
                            write( STDOUT_FILENO, &byte, result );

                        // Handle STRM, SIZE (byte-based) and CHRSIZE (character-based) modes
                        if ( count_to_read > -1 ) {
                            int is_chrsize = ( strcmp( reply_type, "CHRSIZE" ) == 0 );
                            int is_strm = ( strcmp( reply_type, "STRM" ) == 0 );

                            if ( is_strm ) {
                                // STRM mode: count raw bytes and track to stream state
                                bytes_read++;
                                stream.received_bytes++;
                            } else if ( is_chrsize ) {
                                // CHRSIZE mode: count UTF-8 characters
                                // Start of character is 0xxxxxxx (ASCII) or 11xxxxxx (multi-byte)
                                // Continuation bytes are 10xxxxxx
                                unsigned char ubyte = (unsigned char)byte;
                                if ( (ubyte & 0xC0) != 0x80 ) {
                                    utf8_char_count++;
                                }
                            } else {
                                // SIZE mode: count raw bytes
                                bytes_read++;
                            }
                        }
                    }

                    if ( close_at_lf && byte == '\n' ) // TRUE || FALSE line
                        continue_read = 0;

                    else if ( count_to_read > -1 ) {
                        int is_chrsize = ( strcmp( reply_type, "CHRSIZE" ) == 0 );
                        int is_strm = ( strcmp( reply_type, "STRM" ) == 0 );

                        // Check if we've read enough based on response type
                        if ( is_strm ) {
                            // STRM mode: reset when bytes_read >= count_to_read (chunk complete)
                            // Continue reading for next STRM header
                            if ( bytes_read >= count_to_read ) {
                                count_to_read = -1;  /* Reset to header parsing mode */
                                bytes_read = 0;
                                output_bytes = 0;   /* Reset to parse next STRM header */
                                memset(reply_type, 0, sizeof(reply_type));
                                space_seen = 0;
                            }
                        } else if ( is_chrsize ) {
                            // CHRSIZE mode: stop when UTF-8 char_count >= count_to_read
                            if ( utf8_char_count >= count_to_read )
                                continue_read = 0;
                        } else {
                            // SIZE mode: stop when bytes_read >= count_to_read
                            if ( bytes_read >= count_to_read )
                                continue_read = 0;
                        }
                    }
                }
            }
        }
    }

    /* a trailing lone backslash of a cut line is still output */
    if ( line_escape_pending )
        write( STDOUT_FILENO, "\\", 1 );

    if ( strcmp( reply_type, "FALSE" ) <= 0 )
        return 1;
    else
        return 0; // TRUE || SIZE-reply
}

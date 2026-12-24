#!/usr/bin/perl

use v5.34;
use strict;
use warnings FATAL => 'all';
use PostgreSQL::Test::Cluster;
use PostgreSQL::Test::Utils;
use Test::More;
use lib 't';
use chDBTestUtils;

my $node = PostgreSQL::Test::Cluster->new('table-functions');
$node->init;
$node->append_conf(
    'postgresql.conf',
    qq{shared_preload_libraries = 'chdb_hook'\nlog_min_messages = DEBUG1},
);
$node->start;
END { $node->stop('fast') }

$node->safe_psql(postgres => 'CREATE TABLE stuff (id int)');
my $port = PostgreSQL::Test::Cluster::get_free_port;

subtest s3 => sub {
    check_query(
        $node, 'just FROM url',
        qq{COPY stuff FROM 's3://localhost:$port/bucket/prefix/file.csv'},
        qr/\QHTTP response code: 403/,
        qr[\QSELECT * FROM s3({url:String}, NOSIGN, {format:String}, {structure:String}) SETTINGS s3_request_timeout_ms = 30000],
        qr[\Q{ url: "s3://localhost:\E$port\Q/bucket/prefix/file.csv", format: "auto", structure: "id Nullable(Int32)" }],
    );
    check_query(
        $node, 'just TO url',
        qq{COPY stuff TO 's3://localhost:$port/bucket/prefix/file.csv'},
        qr/^$|\QDB::Exception: Message: Access Denied/,
        qr[\QINSERT INTO FUNCTION s3({url:String}, NOSIGN, {format:String}, {structure:String}) SETTINGS s3_truncate_on_insert = 1, s3_request_timeout_ms = 30000],
        qr[\Q{ url: "s3://localhost:\E$port\Q/bucket/prefix/file.csv", format: "auto", structure: "id Nullable(Int32)" }],
    );
    check_query(
        $node, 'FROM all params',
        qq{
            COPY stuff FROM 's3://localhost:$port/bucket/prefix/file.csv' (
                access_key 'key',
                access_secret 'secret',
                session_token 'big fat token',
                format 'parquet',
                structure 'id Int64',
                compression 'lz4',
                timeout 0
            )
        },
        qr/\QHTTP response code: 403/,
        qr[\QSELECT * FROM s3({url:String}, {access_key:String}, {access_secret:String}, {session_token:String}, {format:String}, {structure:String}, {compression:String}) SETTINGS s3_request_timeout_ms = 0],
        qr[\Q{ url: "s3://localhost:\E$port\Q/bucket/prefix/file.csv", access_key: "key", access_secret: "secret", session_token: "big fat token", format: "parquet", structure: "id Int64", compression: "lz4" }],
    );
    check_query(
        $node, 'FROM with no secret',
        qq{
            COPY stuff FROM 's3://localhost:$port/bucket/prefix/file.csv' (
                access_key 'key',
                session_token 'some token',
                format 'parquet',
                structure 'id Int64',
                compression 'lz4',
                timeout 0
            )
        },
        qr/\QHTTP response code: 403/,
        qr[\QSELECT * FROM s3({url:String}, {access_key:String}, {access_secret:String}, {session_token:String}, {format:String}, {structure:String}, {compression:String}) SETTINGS s3_request_timeout_ms = 0],
        qr[\Q{ url: "s3://localhost:\E$port\Q/bucket/prefix/file.csv", access_key: "key", access_secret: "", session_token: "some token", format: "parquet", structure: "id Int64", compression: "lz4" }],
    );
    check_query(
        $node, 'FROM with no token',
        qq{
            COPY stuff FROM 's3://localhost:$port/bucket/prefix/file.csv' (
                access_key 'key',
                format 'parquet',
                structure 'id Int64',
                compression 'lz4',
                timeout 0
            )
        },
        qr/\QHTTP response code: 403/,
        qr[\QSELECT * FROM s3({url:String}, {access_key:String}, {access_secret:String}, {format:String}, {structure:String}, {compression:String}) SETTINGS s3_request_timeout_ms = 0],
        qr[\Q{ url: "s3://localhost:\E$port\Q/bucket/prefix/file.csv", access_key: "key", access_secret: "", format: "parquet", structure: "id Int64", compression: "lz4" }],
    );
    check_query(
        $node, 'FROM with no compression',
        qq{
            COPY stuff FROM 's3://localhost:$port/bucket/prefix/file.csv' (
                format 'parquet',
                structure 'id Int64',
                timeout 0
            )
        },
        qr/\QHTTP response code: 403/,
        qr[\QSELECT * FROM s3({url:String}, NOSIGN, {format:String}, {structure:String}) SETTINGS s3_request_timeout_ms = 0],
        qr[\Q{ url: "s3://localhost:\E$port\Q/bucket/prefix/file.csv", format: "parquet", structure: "id Int64" }],
    );
    check_query(
        $node, 'FROM with no structure',
        qq{
            COPY stuff FROM 's3://localhost:$port/bucket/prefix/file.csv' (
                format 'parquet',
                compression 'snappy',
                timeout 0
            )
        },
        qr/\QHTTP response code: 403/,
        qr[\QSELECT * FROM s3({url:String}, NOSIGN, {format:String}, {structure:String}, {compression:String}) SETTINGS s3_request_timeout_ms = 0],
        qr[\Q{ url: "s3://localhost:\E$port\Q/bucket/prefix/file.csv", format: "parquet", structure: "id Nullable(Int32)", compression: "snappy" }],
    );
    check_query(
        $node, 'FROM with no format',
        qq{
            COPY stuff FROM 's3://localhost:$port/bucket/prefix/file.csv' (
                compression 'snappy',
                timeout 0
            )
        },
        qr/\QHTTP response code: 403/,
        qr[\QSELECT * FROM s3({url:String}, NOSIGN, {format:String}, {structure:String}, {compression:String}) SETTINGS s3_request_timeout_ms = 0],
        qr[\Q{ url: "s3://localhost:\E$port\Q/bucket/prefix/file.csv", format: "auto", structure: "id Nullable(Int32)", compression: "snappy" }],
    );
    check_query(
        $node, 'FROM with just format',
        qq{
            COPY stuff FROM 's3://localhost:$port/bucket/prefix/file.csv' (
                format 'tsv',
                timeout 100
            )
        },
        qr/\QHTTP response code: 403/,
        qr[\QSELECT * FROM s3({url:String}, NOSIGN, {format:String}, {structure:String}) SETTINGS s3_request_timeout_ms = 100],
        qr[\Q{ url: "s3://localhost:\E$port\Q/bucket/prefix/file.csv", format: "tsv", structure: "id Nullable(Int32)" }],
    );
};

subtest gcs => sub {
    # GCS passes url as https and ignores session_token. Otherwise the same as s3.
    check_query(
        $node, 'just FROM url',
        qq{COPY stuff FROM 'gcs://bucket/prefix/file.csv'},
        qr/\Qchdb: error executing chDB query/,
        qr[\QSELECT * FROM gcs({url:String}, NOSIGN, {format:String}, {structure:String}) SETTINGS s3_request_timeout_ms = 30000],
        qr[\Q{ url: "https://storage.googleapis.com/bucket/prefix/file.csv", format: "auto", structure: "id Nullable(Int32)" }],
    );
    check_query(
        $node, 'just TO url',
        qq{COPY stuff TO 'gcs://storage.googleapis.com/bucket/prefix/file.csv'},
        qr/^$|Code: 499/,
        qr[\QINSERT INTO FUNCTION gcs({url:String}, NOSIGN, {format:String}, {structure:String}) SETTINGS s3_truncate_on_insert = 1, s3_request_timeout_ms = 30000],
        qr[\Q{ url: "https://storage.googleapis.com/bucket/prefix/file.csv", format: "auto", structure: "id Nullable(Int32)" }],
    );
    check_query(
        $node, 'FROM all params',
        qq{
            COPY stuff FROM 'gcs://bucket/prefix/file.csv' (
                access_key 'key',
                access_secret 'secret',
                session_token 'big fat token',
                format 'parquet',
                structure 'id Int64',
                compression 'lz4',
                timeout 0
            )
        },
        qr/\Qchdb: error executing chDB query/,
        qr[\QSELECT * FROM gcs({url:String}, {access_key:String}, {access_secret:String}, {format:String}, {structure:String}, {compression:String}) SETTINGS s3_request_timeout_ms = 0],
        qr[\Q{ url: "https://storage.googleapis.com/bucket/prefix/file.csv", access_key: "key", access_secret: "secret", format: "parquet", structure: "id Int64", compression: "lz4" }],
    );
};

subtest http => sub {
    # The url() function just takes url, format, and structure. Timeout is
    # seconds rather than ms.
    check_query(
        $node, 'just FROM url',
        qq{COPY stuff FROM 'http://example.org/path/file.csv'},
        qr/\QHTTP status code: 404\E|\QDB::Exception: Poco::Net::/,
        qr[\QSELECT * FROM url({url:String}, {format:String}, {structure:String}) SETTINGS http_connection_timeout=30, http_max_tries=1],
        qr[\Q{ url: "http://example.org/path/file.csv", format: "auto", structure: "id Nullable(Int32)" }],
    );
    check_query(
        $node, 'just TO url',
        qq{COPY stuff TO 'http://example.org/path/file.csv'},
        qr/^$/, # XXX Why doesn't this fail?
        qr[\QINSERT INTO FUNCTION url({url:String}, {format:String}, {structure:String}) SETTINGS http_connection_timeout=30, http_max_tries=1],
        qr[\Q{ url: "http://example.org/path/file.csv", format: "auto", structure: "id Nullable(Int32)" }],
    );
    check_query(
        $node, 'FROM format, structure, round up timeout',
        qq{COPY stuff FROM 'http://example.org/path/file.csv' (FORMAT 'TabSeparated', structure 'id Int32', timeout 500)},
        qr/\QHTTP status code: 404\E|\QDB::Exception: Poco::Net::/,
        qr[\QSELECT * FROM url({url:String}, {format:String}, {structure:String}) SETTINGS http_connection_timeout=1, http_max_tries=1],
        qr[\Q{ url: "http://example.org/path/file.csv", format: "TabSeparated", structure: "id Int32" }],
    );
    check_query(
        $node, 'TO structure, round up timeout',
        qq{COPY stuff FROM 'http://example.org/path/file.csv' (structure 'id Int32', timeout 1500)},
        qr/\QHTTP status code: 404\E|\QDB::Exception: Poco::Net::/,
        qr[\QSELECT * FROM url({url:String}, {format:String}, {structure:String}) SETTINGS http_connection_timeout=2, http_max_tries=1],
        qr[\Q{ url: "http://example.org/path/file.csv", format: "auto", structure: "id Int32" }],
    );
    check_query(
        $node, 'TO format',
        qq{COPY stuff FROM 'http://example.org/path/file.csv' (format 'CSV', timeout 100)},
        qr/\QHTTP status code: 404\E|\QDB::Exception: Poco::Net::/,
        qr[\QSELECT * FROM url({url:String}, {format:String}, {structure:String}) SETTINGS http_connection_timeout=1, http_max_tries=1],
        qr[\Q{ url: "http://example.org/path/file.csv", format: "CSV", structure: "id Nullable(Int32)" }],
    );
};

subtest azure => sub {
    # The Azure URL must be converted, and requires all three of its parts
    # plus account_name and account_key. It also orders for the last three
    # options: format,compression,structure vs. format,structure,compression
    # for the others. Will be glad when ClickHouse adds
    # [named parameters](https://github.com/ClickHouse/ClickHouse/issues/108802).

    local $@;
    eval { $node->safe_psql(postgres => q{COPY stuff FROM 'az://no-dot/foo/bar'}) };
    like $@, qr/\Qchdb: Azure URL missing the storage account host/,
        'Should have error for invalid host name';

    $@ = undef;
    eval { $node->safe_psql(postgres => q{COPY stuff FROM 'az://example.com'}) };
    like $@, qr/\Qchdb: Azure URL missing the container name/,
        'Should have error for missing container name';

    $@ = undef;
    eval { $node->safe_psql(postgres => q{COPY stuff FROM 'az://example.com/'}) };
    like $@, qr/\Qchdb: Azure URL missing the container name/,
        'Should have error for no container name after slash';

    $@ = undef;
    eval { $node->safe_psql(postgres => q{COPY stuff FROM 'abfs://hi.example.com/'}) };
    like $@, qr/\Qchdb: Azure ABFS URL missing the container part/,
        'Should have error for no container in abfs URL';

    check_query(
        $node, 'just FROM azure',
        q{COPY stuff FROM 'az://example.org/path/file.csv'},
        qr/Azure::Storage::StorageException: 404 Not Found|Azure::Core::Http::TransportException|\Qerror executing chDB query\E/,
        qr[\QSELECT * FROM azureBlobStorage({url:String}, {container:String}, {path:String}, {account_name:String}, {account_key:String}, {format:String}, {compression:String}, {structure:String}) SETTINGS azure_request_timeout_ms=30000],
        qr[\Q{ url: "https://example.org", container: "path", path: "file.csv", account_name: "", account_key: "", format: "auto", compression: "auto", structure: "id Nullable(Int32)" }],
    );
    check_query(
        $node, 'to azure with query',
        q{COPY stuff TO 'az://example.org/path/file.csv?x=y&abc=12'},
        qr/^$|\QDB::Exception: std::out_of_range: map::at:  key not found.\E|\Qchdb: error finishing chDB query\E/,
        qr[\QINSERT INTO FUNCTION azureBlobStorage({url:String}, {container:String}, {path:String}, {account_name:String}, {account_key:String}, {format:String}, {compression:String}, {structure:String}) SETTINGS azure_truncate_on_insert = 1, azure_request_timeout_ms=30000],
        qr[\Q{ url: "https://example.org?x=y&abc=12", container: "path", path: "file.csv", account_name: "", account_key: "", format: "auto", compression: "auto", structure: "id Nullable(Int32)" }],
    );
    check_query(
        $node, 'FROM azure with no path',
        q{COPY stuff FROM 'az://example.org/container'},
        qr/The data format cannot be detected by the contents/, # XXX az just borked
        qr[\QSELECT * FROM azureBlobStorage({url:String}, {container:String}, {path:String}, {account_name:String}, {account_key:String}, {format:String}, {compression:String}, {structure:String}) SETTINGS azure_request_timeout_ms=30000],
        qr[\Q{ url: "https://example.org", container: "container", path: "", account_name: "", account_key: "", format: "auto", compression: "auto", structure: "id Nullable(Int32)" }],
    );
    check_query(
        $node, 'FROM Azure with all args',
        q{
            COPY stuff FROM 'azure://acc.example.org/xyz/yep.csv' (
                access_key 'ac_name',
                access_secret 'ac_key',
                session_token 'big fat token',
                format 'tsv',
                structure 'id Int32',
                compression 'lz4',
                timeout 200
            )
        },
        qr/Unexpected end of Base64 encoded string/, # XXX az just borked
        qr[\QSELECT * FROM azureBlobStorage({url:String}, {container:String}, {path:String}, {account_name:String}, {account_key:String}, {format:String}, {compression:String}, {structure:String}) SETTINGS azure_request_timeout_ms=200],
        qr[\Q{ url: "https://acc.example.org", container: "xyz", path: "yep.csv", account_name: "ac_name", account_key: "ac_key", format: "tsv", compression: "lz4", structure: "id Int32" }],
    );

    check_query(
        $node, 'FROM abfs with compression & structure',
        q{COPY stuff FROM 'abfs://container@account/xyz/yep.csv' (access_key 'ac-key', compression 'snappy', structure 'x String')},
        qr/Azure::Core::Http::TransportException: Code: 198|Azure::Storage::StorageException|\Qchdb: error executing chDB query\E/,
        qr[\QSELECT * FROM azureBlobStorage({url:String}, {container:String}, {path:String}, {account_name:String}, {account_key:String}, {format:String}, {compression:String}, {structure:String}) SETTINGS azure_request_timeout_ms=30000],
        qr[\Q{ url: "https://account.blob.core.windows.net", container: "container", path: "xyz/yep.csv", account_name: "ac-key", account_key: "", format: "auto", compression: "snappy", structure: "x String" }],
    );

    check_query(
        $node, 'FROM abfss host with structure',
        q{COPY stuff FROM 'abfss://hi@example.org/xyz/yep.csv' (access_key 'ac-key', structure 'x String')},
        qr/Azure::Storage::StorageException: 404 Not Found|DB::Exception: Azure::Core::Http::TransportException|\Qchdb: error executing chDB query\E/,
        qr[\QSELECT * FROM azureBlobStorage({url:String}, {container:String}, {path:String}, {account_name:String}, {account_key:String}, {format:String}, {compression:String}, {structure:String}) SETTINGS azure_request_timeout_ms=30000],
        qr[\Q{ url: "https://example.org", container: "hi", path: "xyz/yep.csv", account_name: "ac-key", account_key: "", format: "auto", compression: "auto", structure: "x String" }],
    );

    check_query(
        $node, 'FROM no-path abfs with format only',
        q{COPY stuff FROM 'abfs://slick@example.org' (format 'TSV')},
        qr/Azure::Storage::StorageException: 404 Not Found|Azure::Core::Http::TransportException|\Qchdb: error executing chDB query\E/,
        qr[\QSELECT * FROM azureBlobStorage({url:String}, {container:String}, {path:String}, {account_name:String}, {account_key:String}, {format:String}, {compression:String}, {structure:String}) SETTINGS azure_request_timeout_ms=30000],
        qr[\Q{ url: "https://example.org", container: "slick", path: "", account_name: "", account_key: "", format: "TSV", compression: "auto", structure: "id Nullable(Int32)" }],
    );
};

subtest file => sub {
    # No relative path.
    local $@;
    eval { $node->safe_psql(postgres => q{COPY stuff FROM 'file://hi.csv'}) };
    like $@, qr/\Qchdb: relative path not allowed for COPY to file URL/,
        'Should have error for relative path';

    my $dir = $node->basedir;
    check_query(
        $node, 'just FROM file',
        qq{COPY stuff FROM 'file://$dir/nonesuch.csv'},
        qr/nonesuch.csv doesn't exist/,
        qr[\QSELECT * FROM file({path:String}, {format:String}, {structure:String})],
        qr[\Q{ path: "$dir/nonesuch.csv", format: "auto", structure: "id Nullable(Int32)" }],
    );

    check_query(
        $node, 'all options',
        qq{COPY stuff FROM 'file://$dir/nonesuch.csv' (compression 'lz4', structure 'z Int8', format 'tsv')},
        qr/nonesuch.csv doesn't exist/,
        qr[\QSELECT * FROM file({path:String}, {format:String}, {structure:String}, {compression:String})],
        qr[\Q{ path: "$dir/nonesuch.csv", format: "tsv", structure: "z Int8", compression: "lz4" }],
    );

    check_query(
        $node, 'FROM with delimiter',
        qq{
            COPY stuff FROM 'file://$dir/nonesuch.csv' (
                format 'CSV', delimiter '|'
            )
        },
        qr/nonesuch.csv doesn't exist/,
        qr[\QSELECT * FROM file({path:String}, {format:String}, {structure:String})],
        qr[\Q{ path: "$dir/nonesuch.csv", format: "CSV", structure: "id Nullable(Int32)", format_csv_delimiter: "|" }],
    );

    local $@;
    eval {
        $node->safe_psql(
            postgres => qq{
                COPY stuff FROM 'file://$dir/nonesuch.csv' (
                    format 'CSV', delimiter '||'
                )
            }
        )
    };
    like $@, qr/COPY delimiter must be a single one-byte character/,
        'Reject a multi-character delimiter';
    unlike join("\n", server_log($node)), qr/executing chDB query/,
        'Should not send a multi-character delimiter to the helper';

    $@ = undef;
    eval {
        $node->safe_psql(
            postgres => qq{
                COPY stuff FROM 'file://$dir/nonesuch.csv' (
                    format 'CSV', delimiter E'\\n'
                )
            }
        )
    };
    like $@, qr/COPY delimiter cannot be newline or carriage return/,
        'Reject an end-of-line delimiter';
    unlike join("\n", server_log($node)), qr/executing chDB query/,
        'Should not send an end-of-line delimiter to the helper';

    $@ = undef;
    eval {
        $node->safe_psql(
            postgres => qq{
                COPY stuff FROM 'file://$dir/nonesuch.csv' (
                    format 'CSV', delimiter '"'
                )
            }
        )
    };
    like $@, qr/COPY delimiter and quote must be different/,
        'Reject the CSV quote as a delimiter';
    unlike join("\n", server_log($node)), qr/executing chDB query/,
        'Should not send the CSV quote as a delimiter to the helper';

    $@ = undef;
    eval {
        $node->safe_psql(
            postgres => qq{
                COPY stuff FROM 'file://$dir/nonesuch.csv' (
                    format_csv_delimiter '|'
                )
            }
        )
    };
    like $@, qr/chdb: option "format_csv_delimiter" not supported/,
        'Reject canonical ClickHouse setting names';

    $@ = undef;
    eval {
        $node->safe_psql(
            postgres => qq{
                COPY stuff FROM 'file://$dir/nonesuch.csv' (
                    csv_delimiter '|'
                )
            }
        )
    };
    like $@, qr/chdb: option "csv_delimiter" not supported/,
        'Reject shortened ClickHouse setting names';

    $@ = undef;
    eval {
        $node->safe_psql(
            postgres => qq{
                COPY stuff FROM 'file://$dir/nonesuch.csv' (
                    delimiter '|', delimiter ','
                )
            }
        )
    };
    like $@, qr/chdb: conflicting or redundant format settings/,
        'Reject a format setting specified more than once';

    $@ = undef;
    eval {
        $node->safe_psql(
            postgres => qq{
                COPY stuff FROM 'file://$dir/nonesuch.csv' (
                    format_schema '/etc/passwd'
                )
            }
        )
    };
    like $@, qr/chdb: option "format_schema" not supported/,
        'Reject unmapped ClickHouse settings';
    unlike join("\n", server_log($node)), qr/executing chDB query/,
        'Should not send an unmapped setting to the helper';

    check_query(
        $node, 'just TO file',
        qq{COPY stuff TO 'file://$dir/nonesuch.csv'},
        qr/^$/,
        qr[\QINSERT INTO FUNCTION file({path:String}, {format:String}, {structure:String}) SETTINGS engine_file_truncate_on_insert=1],
        qr[\Q{ path: "$dir/nonesuch.csv", format: "auto", structure: "id Nullable(Int32)" }],
    );

    check_query(
        $node, 'COPY TO with delimiter',
        qq{
            COPY stuff TO 'file://$dir/delimited.csv' (format 'CSV', delimiter '|')
        },
        qr/^$/,
        qr[\QINSERT INTO FUNCTION file({path:String}, {format:String}, {structure:String}) SETTINGS engine_file_truncate_on_insert=1],
        qr[\Q{ path: "$dir/delimited.csv", format: "CSV", structure: "id Nullable(Int32)", format_csv_delimiter: "|" }],
    );

    is slurp_file("$dir/nonesuch.csv"), '', 'File should exist but be empty';
};

subtest hdfs => sub {
    check_query(
        $node, 'just FROM url',
        qq{COPY stuff FROM 'hdfs://localhost:$port/bucket/prefix/file.csv'},
        qr/\QDB::Exception: Unable to connect to HDFS\E|\QUnknown table function hdfs/, # XXX WTF
        qr[\QSELECT * FROM hdfs({url:String}, {format:String}, {structure:String})],
        qr[\Q{ url: "hdfs://localhost:\E$port\Q/bucket/prefix/file.csv", format: "auto", structure: "id Nullable(Int32)" }],
    );

    check_query(
        $node, 'just TO url',
        qq{COPY stuff TO 'hdfs://localhost:$port/bucket/prefix/file.csv'},
        qr/\QDB::Exception: Unable to connect to HDFS\E|\QUnknown table function hdfs\E|\Qchdb: error finishing chDB query\E/, # XXX WTF
        qr[\QINSERT INTO FUNCTION hdfs({url:String}, {format:String}, {structure:String}) SETTINGS hdfs_truncate_on_insert = 1],
        qr[\Q{ url: "hdfs://localhost:\E$port\Q/bucket/prefix/file.csv", format: "auto", structure: "id Nullable(Int32)" }],
    );
    check_query(
        $node, 'FROM url with format and structure',
        qq{COPY stuff FROM 'hdfs://localhost:$port/bucket/prefix/file.csv' (FORMAT 'TSV', STRUCTURE 'a Int8')},
        qr/\QDB::Exception: Unable to connect to HDFS\E|\QUnknown table function hdfs/, # XXX WTF
        qr[\QSELECT * FROM hdfs({url:String}, {format:String}, {structure:String})],
        qr[\Q{ url: "hdfs://localhost:\E$port\Q/bucket/prefix/file.csv", format: "TSV", structure: "a Int8" }],
    );
    check_query(
        $node, 'FROM url with structure',
        qq{COPY stuff FROM 'hdfs://localhost:$port/bucket/prefix/file.csv' (STRUCTURE 'a UInt8')},
        qr/\QDB::Exception: Unable to connect to HDFS\E|\QUnknown table function hdfs/, # XXX WTF
        qr[\QSELECT * FROM hdfs({url:String}, {format:String}, {structure:String})],
        qr[\Q{ url: "hdfs://localhost:\E$port\Q/bucket/prefix/file.csv", format: "auto", structure: "a UInt8" }],
    );
    check_query(
        $node, 'FROM url with format',
        qq{COPY stuff FROM 'hdfs://localhost:$port/bucket/prefix/file.csv' (format 'TabSeparated')},
        qr/\QDB::Exception: Unable to connect to HDFS\E|\QUnknown table function hdfs/, # XXX WTF
        qr[\QSELECT * FROM hdfs({url:String}, {format:String}, {structure:String})],
        qr[\Q{ url: "hdfs://localhost:\E$port\Q/bucket/prefix/file.csv", format: "TabSeparated", structure: "id Nullable(Int32)" }],
    );
};

done_testing;

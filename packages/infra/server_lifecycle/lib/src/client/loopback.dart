/// Where a server on this machine answers [path].
Uri loopbackUri(int port, String path) =>
    Uri(scheme: 'http', host: '127.0.0.1', port: port, path: path);

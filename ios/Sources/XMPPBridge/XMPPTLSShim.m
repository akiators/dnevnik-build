//
//  XMPPTLSShim.m
//  Реализация STARTTLS-апгрейда на Secure Transport.
//
#import "XMPPTLSShim.h"
#include <sys/socket.h>
#include <errno.h>

@implementation XMPPTLSShim {
    SSLContextRef _context;
    int _fd;
}

// IO-колбэки Secure Transport: connection ref = указатель на дескриптор сокета.

static OSStatus ShimRead(SSLConnectionRef connection, void *data, size_t *dataLength) {
    int fd = *(int *)connection;
    size_t wanted = *dataLength;
    size_t total = 0;
    while (total < wanted) {
        ssize_t n = recv(fd, (char *)data + total, wanted - total, 0);
        if (n > 0) {
            total += (size_t)n;
        } else if (n == 0) {
            break;
        } else {
            if (errno == EINTR) continue;
            return errSSLClosedAbort;
        }
    }
    *dataLength = total;
    return total == wanted ? noErr : errSSLClosedGraceful;
}

static OSStatus ShimWrite(SSLConnectionRef connection, const void *data, size_t *dataLength) {
    int fd = *(int *)connection;
    size_t wanted = *dataLength;
    size_t total = 0;
    while (total < wanted) {
        ssize_t n = send(fd, (const char *)data + total, wanted - total, 0);
        if (n > 0) {
            total += (size_t)n;
        } else if (n < 0 && errno == EINTR) {
            continue;
        } else {
            return errSSLClosedAbort;
        }
    }
    *dataLength = total;
    return noErr;
}

- (OSStatus)handshakeOnSocket:(int)fd peerName:(NSString *)peerName {
    _fd = fd;
    SSLContextRef context = SSLCreateContext(NULL, kSSLClientSide, kSSLStreamType);
    if (!context) return errSSLInternal;

    OSStatus status = SSLSetSessionOption(context, kSSLSessionOptionBreakOnServerAuth, NO);
    if (status == errSecSuccess) {
        status = SSLSetPeerDomainName(context, peerName.UTF8String, strlen(peerName.UTF8String));
    }
    if (status == errSecSuccess) {
        SSLSetIOFuncs(context, ShimRead, ShimWrite);
        status = SSLSetConnection(context, (_fd));
    }
    if (status == errSecSuccess) {
        status = SSLHandshake(context);
    }
    if (status == errSecSuccess) {
        _context = context;
    } else {
        CFRelease(context);
    }
    return status;
}

- (OSStatus)read:(void *)buffer length:(int *)outLen {
    if (!_context) return errSSLNotInitialized;
    size_t processed = 0;
    OSStatus status = SSLRead(_context, buffer, (size_t)*outLen, &processed);
    *outLen = (int)processed;
    return status;
}

- (OSStatus)write:(const void *)buffer length:(int)length {
    if (!_context) return errSSLNotInitialized;
    size_t processed = 0;
    return SSLWrite(_context, buffer, (size_t)length, &processed);
}

- (void)dispose {
    if (_context) {
        CFRelease(_context);
        _context = NULL;
    }
}

@end

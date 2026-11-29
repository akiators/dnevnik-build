//
//  XMPPTLSShim.h
//  Мост ObjC→Swift для STARTTLS на существующем TCP-сокете.
//  Secure Transport недоступен из Swift в новых SDK (но не удалён из ObjC),
//  а Network.framework не умеет повышать TLS в установленном соединении.
//  Валидация сертификата: цепочка + имя хоста (SSLSetPeerDomainName),
//  kSSLSessionOptionBreakOnServerAuth выключен — политики по умолчанию.
//
#import <Foundation/Foundation.h>
#import <Security/Security.h>

NS_ASSUME_NONNULL_BEGIN

@interface XMPPTLSShim : NSObject

/// Рукопожатие TLS поверх уже подключённого BSD-сокета.
/// @return errSecSuccess (0) при успехе, иначе OSStatus.
- (OSStatus)handshakeOnSocket:(int)fd peerName:(NSString *)peerName;

/// Чтение через TLS. Пишет число прочитанных байт в outLen.
/// @return errSecSuccess при успехе.
- (OSStatus)read:(void *)buffer length:(int *)outLen;

/// Запись через TLS. @return errSecSuccess при успехе.
- (OSStatus)write:(const void *)buffer length:(int)length;

/// Освободить контекст.
- (void)dispose;

@end

NS_ASSUME_NONNULL_END

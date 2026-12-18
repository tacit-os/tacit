package backend

/*
#cgo LDFLAGS: -framework Security -framework CoreFoundation
#include <Security/Security.h>
#include <stdlib.h>

// SecItem defaults to the file-based keychain on macOS, where existing
// grammad credentials were written.
static CFMutableDictionaryRef credentialQuery(const char *id, CFIndex len) {
	CFStringRef account = CFStringCreateWithBytes(NULL, (const UInt8 *)id, len, kCFStringEncodingUTF8, false);
	if (!account) return NULL;
	CFMutableDictionaryRef query = CFDictionaryCreateMutable(NULL, 0,
		&kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
	if (query) {
		CFDictionarySetValue(query, kSecClass, kSecClassGenericPassword);
		CFDictionarySetValue(query, kSecAttrService, CFSTR("org.tacit.grammad"));
		CFDictionarySetValue(query, kSecAttrAccount, account);
	}
	CFRelease(account);
	return query;
}

static OSStatus readCredential(const char *id, CFIndex len, CFTypeRef *value) {
	CFMutableDictionaryRef query = credentialQuery(id, len);
	if (!query) return errSecParam;
	CFDictionarySetValue(query, kSecReturnData, kCFBooleanTrue);
	OSStatus result = SecItemCopyMatching(query, value);
	CFRelease(query);
	return result;
}

static OSStatus addCredential(const char *id, CFIndex len, const UInt8 *value, CFIndex size) {
	CFMutableDictionaryRef query = credentialQuery(id, len);
	if (!query) return errSecParam;
	CFDataRef data = CFDataCreate(NULL, value, size);
	if (!data) {
		CFRelease(query);
		return errSecAllocate;
	}
	CFDictionarySetValue(query, kSecValueData, data);
	OSStatus result = SecItemAdd(query, NULL);
	if (result == errSecDuplicateItem) {
		CFDictionaryRemoveValue(query, kSecValueData);
		const void *keys[] = { kSecValueData };
		const void *values[] = { data };
		CFDictionaryRef changes = CFDictionaryCreate(NULL, keys, values, 1,
			&kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
		result = changes ? SecItemUpdate(query, changes) : errSecAllocate;
		if (changes) CFRelease(changes);
	}
	CFRelease(data);
	CFRelease(query);
	return result;
}

static OSStatus deleteCredential(const char *id, CFIndex len) {
	CFMutableDictionaryRef query = credentialQuery(id, len);
	if (!query) return errSecParam;
	OSStatus result = SecItemDelete(query);
	CFRelease(query);
	return result == errSecItemNotFound ? errSecSuccess : result;
}
*/
import "C"

import (
	"context"
	"unsafe"
)

type SystemCredentials struct{}

func (SystemCredentials) Get(ctx context.Context, id string) ([]byte, error) {
	if err := ctx.Err(); err != nil {
		return nil, err
	}
	key := C.CString(id)
	defer C.free(unsafe.Pointer(key))
	var value C.CFTypeRef
	if C.readCredential(key, C.CFIndex(len(id)), &value) != C.errSecSuccess {
		return nil, ErrCredentialStore
	}
	defer C.CFRelease(value)
	if C.CFGetTypeID(value) != C.CFDataGetTypeID() {
		return nil, ErrCredentialStore
	}
	data := C.CFDataRef(value)
	size := C.CFDataGetLength(data)
	if size > 1<<31-1 {
		return nil, ErrCredentialStore
	}
	return C.GoBytes(unsafe.Pointer(C.CFDataGetBytePtr(data)), C.int(size)), nil
}

func (SystemCredentials) Put(ctx context.Context, id string, value []byte) error {
	if err := ctx.Err(); err != nil {
		return err
	}
	key := C.CString(id)
	defer C.free(unsafe.Pointer(key))
	if len(value) == 0 || C.addCredential(key, C.CFIndex(len(id)), (*C.UInt8)(&value[0]), C.CFIndex(len(value))) != C.errSecSuccess {
		return ErrCredentialStore
	}
	return nil
}

func (SystemCredentials) Delete(ctx context.Context, id string) error {
	if err := ctx.Err(); err != nil {
		return err
	}
	key := C.CString(id)
	defer C.free(unsafe.Pointer(key))
	if C.deleteCredential(key, C.CFIndex(len(id))) != C.errSecSuccess {
		return ErrCredentialStore
	}
	return nil
}

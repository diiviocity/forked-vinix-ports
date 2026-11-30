#define OPENSSL_SUPPRESS_DEPRECATED
#include <openssl/ec.h>

/* Applications from the release can import each of these OpenSSL 3 symbols. */
int main(void) {
    const EC_METHOD *methods[] = {
        EC_GFp_nistp224_method(), EC_GFp_nistp256_method(), EC_GFp_nistp521_method()
    };
    for (unsigned i = 0; i < sizeof(methods) / sizeof(methods[0]); ++i) {
        if (!methods[i])
            return 1;
        EC_GROUP *group = EC_GROUP_new(methods[i]);
        if (!group)
            return 2;
        EC_GROUP_free(group);
    }
    return 0;
}

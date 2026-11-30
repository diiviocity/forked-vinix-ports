#include <gpgme.h>
#include <string.h>

int main(void)
{
    gpgme_data_t data;
    char bytes[5];
    if (gpgme_check_version("1.24.1") == NULL ||
        gpgme_data_new_from_mem(&data, "Vinix", sizeof(bytes), 1))
        return 1;
    const int failed = gpgme_data_read(data, bytes, sizeof(bytes)) != sizeof(bytes) ||
                       memcmp(bytes, "Vinix", sizeof(bytes)) != 0;
    gpgme_data_release(data);
    return failed;
}

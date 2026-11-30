#include <locale.h>
#include <stdint.h>
#include <stdlib.h>
#include <wchar.h>

int main(void) {
    if (!setlocale(LC_CTYPE, "C.UTF-8") || sizeof(wchar_t) != 4 || WCHAR_MAX < INT32_MAX)
        return EXIT_FAILURE;
    wchar_t wc;
    mbstate_t state = {0};
    return mbrtowc(&wc, "\xf0\x9f\x8c\x8d", 4, &state) == 4 && wc == 0x1f30d
        ? EXIT_SUCCESS : EXIT_FAILURE;
}

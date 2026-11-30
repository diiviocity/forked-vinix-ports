#define MPFR_WANT_DECIMAL_FLOATS
#include <mpfr.h>
#include <stdio.h>

int main(void)
{
    volatile _Decimal64 input64 = 1234567890123456.dd;
    volatile _Decimal128 input128 = 1234567890123456789012345678901234.dl;
    mpfr_t number;
    mpfr_init2(number, 160);
    int valid = mpfr_buildopt_decimal_p()
        && mpfr_set_decimal64(number, input64, MPFR_RNDN) == 0
        && mpfr_get_decimal64(number, MPFR_RNDN) == input64
        && mpfr_set_decimal128(number, input128, MPFR_RNDN) == 0
        && mpfr_get_decimal128(number, MPFR_RNDN) == input128;
    mpfr_clear(number);
    if (!valid)
        return 1;
    puts("MPFR round-tripped C decimal64 and decimal128");
    return 0;
}

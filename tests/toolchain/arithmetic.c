#include <gmp.h>
#include <mpfr.h>
#include <mpc.h>
#include <stdio.h>

int main(void)
{
    mpz_t integer;
    mpfr_t real;
    mpc_t number;
    mpz_init_set_ui(integer, 27);
    mpz_mul_ui(integer, integer, 11);
    mpfr_init2(real, 128);
    mpfr_set_z(real, integer, MPFR_RNDN);
    mpc_init2(number, 128);
    mpc_set_fr(number, real, MPC_RNDNN);
    mpc_sqr(number, number, MPC_RNDNN);
    int ok = mpfr_cmp_ui(mpc_realref(number), 88209) == 0
          && mpfr_zero_p(mpc_imagref(number));
    mpc_clear(number);
    mpfr_clear(real);
    mpz_clear(integer);
    if (ok)
        puts("Vinix C, GMP, MPFR and MPC passed");
    return ok ? 0 : 1;
}

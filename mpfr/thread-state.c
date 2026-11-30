#include <mpfr.h>
#include <pthread.h>
#include <stdio.h>

static pthread_barrier_t changed;
static pthread_barrier_t checked;

static void *set_worker_defaults(void *unused)
{
    (void)unused;
    mpfr_set_default_prec(113);
    mpfr_set_default_rounding_mode(MPFR_RNDD);
    mpfr_clear_flags();
    mpfr_set_overflow();
    pthread_barrier_wait(&changed);
    pthread_barrier_wait(&checked);
    return NULL;
}

int main(void)
{
    pthread_t thread;
    if (pthread_barrier_init(&changed, NULL, 2) ||
        pthread_barrier_init(&checked, NULL, 2))
        return 1;
    mpfr_set_default_prec(67);
    mpfr_set_default_rounding_mode(MPFR_RNDU);
    mpfr_clear_flags();
    mpfr_set_underflow();
    if (pthread_create(&thread, NULL, set_worker_defaults, NULL))
        return 1;
    pthread_barrier_wait(&changed);
    int independent = mpfr_get_default_prec() == 67
        && mpfr_get_default_rounding_mode() == MPFR_RNDU
        && mpfr_underflow_p() && !mpfr_overflow_p();
    pthread_barrier_wait(&checked);
    if (pthread_join(thread, NULL))
        return 1;
    pthread_barrier_destroy(&changed);
    pthread_barrier_destroy(&checked);
    if (!independent || !mpfr_buildopt_tls_p()) {
        fputs("MPFR thread-local defaults or flags changed\n", stderr);
        return 1;
    }
    puts("MPFR kept separate precision, rounding and flags in two threads");
    return 0;
}

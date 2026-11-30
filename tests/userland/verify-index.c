/* Exercise the GPGME OpenPGP engine used by vpac against a detached signature. */
#include <gpgme.h>
#include <stdio.h>
#include <string.h>

static int check(gpgme_error_t err, const char *operation)
{
    if (err)
        fprintf(stderr, "%s: %s\n", operation, gpgme_strerror(err));
    return err != 0;
}

int main(int argc, char **argv)
{
    if (argc != 5 || (strcmp(argv[1], "valid") && strcmp(argv[1], "damaged")))
        return 2;
    gpgme_check_version(NULL);
    gpgme_ctx_t ctx;
    if (check(gpgme_new(&ctx), "create GPGME context"))
        return 1;
    gpgme_data_t signature = NULL, input = NULL;
    int result = 1;
    if (check(gpgme_set_protocol(ctx, GPGME_PROTOCOL_OpenPGP), "select OpenPGP") ||
        check(gpgme_data_new_from_file(&signature, argv[2], 1), "read signature") ||
        check(gpgme_data_new_from_file(&input, argv[3], 1), "read index") ||
        check(gpgme_op_verify(ctx, signature, input, NULL), "verify index"))
        goto done;
    gpgme_verify_result_t verification = gpgme_op_verify_result(ctx);
    gpgme_signature_t sig = verification ? verification->signatures : NULL;
    if (!sig || sig->next) {
        fprintf(stderr, "expected one index signature\n");
        goto done;
    }
    printf("GPGME %s index: %s, signer %s\n", argv[1], gpgme_strerror(sig->status),
           sig->fpr ? sig->fpr : "unknown");
    if (!strcmp(argv[1], "valid"))
        result = sig->status || !sig->fpr || strcmp(sig->fpr, argv[4]);
    else
        result = gpgme_err_code(sig->status) != GPG_ERR_BAD_SIGNATURE;
done:
    if (signature) gpgme_data_release(signature);
    if (input) gpgme_data_release(input);
    gpgme_release(ctx);
    return result;
}

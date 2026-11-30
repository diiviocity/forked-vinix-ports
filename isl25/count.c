#include <isl/ctx.h>
#include <isl/set.h>
#include <isl/val.h>

int main(void) {
    isl_ctx *ctx = isl_ctx_alloc();
    isl_set *set = isl_set_read_from_str(ctx, "{ [i] : 0 <= i <= 3 }");
    isl_val *n = isl_set_count_val(set);
    int ok = n && isl_val_eq_si(n, 4) == isl_bool_true;
    isl_val_free(n);
    isl_set_free(set);
    isl_ctx_free(ctx);
    return !ok;
}

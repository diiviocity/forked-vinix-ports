#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <readline/history.h>
#include <readline/readline.h>

int main(void) {
    using_history();
    add_history("Vinix history");
    HIST_ENTRY *entry = history_get(history_base);
    int valid = rl_readline_version == RL_READLINE_VERSION && entry &&
        strcmp(entry->line, "Vinix history") == 0;
    clear_history();
    return valid ? EXIT_SUCCESS : EXIT_FAILURE;
}

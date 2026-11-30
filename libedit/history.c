#include <histedit.h>
#include <string.h>

int main(void) {
    HistEvent event;
    History *history_state = history_init();
    if (!history_state)
        return 1;
    if (history(history_state, &event, H_SETSIZE, 4) < 0 ||
        history(history_state, &event, H_ENTER, "vinix") < 0 ||
        history(history_state, &event, H_FIRST) < 0 ||
        strcmp(event.str, "vinix") != 0)
        return 1;
    history_end(history_state);
    return 0;
}

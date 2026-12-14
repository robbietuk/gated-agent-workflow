// Mistakes the starter .clang-tidy catches. `clang-tidy bad.cpp -- -std=c++17` fails.
#include <string>
#include <utility>
#include <vector>

struct Alarm {
    std::string text;
};

int to_percent(double fraction) {
    int percent = fraction * 100;  // narrowing: 99.9 % becomes 99
    return percent;
}

void queue_alarm(std::vector<Alarm>& queue, Alarm alarm) {
    queue.push_back(std::move(alarm));
    if (alarm.text.empty()) {  // use after move: always empty here
        queue.pop_back();
    }
}

Alarm* find_alarm(std::vector<Alarm>& queue) {
    if (queue.empty()) {
        return 0;  // 0 as a null pointer
    }
    return &queue.front();
}

# Quadra

Read CONSTRAINTS.md before writing code. Do not weaken it to make a change pass.

- Check after each edit: `Scripts/check.sh fast`. Check before calling a task done: `Scripts/check.sh`.
- Build the app: `Scripts/build-app.sh`. Relaunch: `pkill -x Quadra; open build/Quadra.app`.
- The rebuild plan and task list are in `tasks/plan.md` and `tasks/todo.md`.

.pragma library

const DAY = 24 * 3600 * 1000;
const deadlines = ["Atrasadas", "Hoje", "Próximos 7 dias", "Mais adiante", "Sem prazo"];
const priorities = ["Urgente", "Alta", "Normal", "Baixa", "Sem prioridade"];

function startOfDay(now) {
    const date = new Date(now);
    return new Date(date.getFullYear(), date.getMonth(), date.getDate()).getTime();
}

// 0 overdue, 1 today, 2 next 7 days, 3 later, 4 no deadline.
function deadlineBucket(due, now) {
    if (due === null || due === undefined)
        return 4;
    const today = startOfDay(now);
    if (due < today)
        return 0;
    if (due < today + DAY)
        return 1;
    return due < today + 8 * DAY ? 2 : 3;
}

function priorityLevel(task) {
    return task.priority?.level ?? 5;
}

function overdueCount(tasks, now) {
    return (tasks || []).filter(task => deadlineBucket(task.due, now) === 0).length;
}

function statusRank(task) {
    return {open: 0, custom: 1, done: 2, closed: 3}[task.statusType] ?? 1;
}

// Sorts the tasks for one grouping and tags each with its section title.
function arrange(tasks, mode, now) {
    const key = task => {
        if (mode === "priority")
            return [priorityLevel(task), deadlineBucket(task.due, now)];
        if (mode === "status")
            return [statusRank(task), task.status.toLowerCase(), priorityLevel(task)];
        return [deadlineBucket(task.due, now), priorityLevel(task)];
    };
    const section = task => mode === "priority" ? priorities[priorityLevel(task) - 1]
        : mode === "status" ? task.status : deadlines[deadlineBucket(task.due, now)];
    return (tasks || []).map(task => ({task, key: key(task)})).sort((a, b) => {
        for (let i = 0; i < a.key.length; ++i)
            if (a.key[i] !== b.key[i])
                return a.key[i] < b.key[i] ? -1 : 1;
        return (a.task.due ?? Infinity) - (b.task.due ?? Infinity) || a.task.name.localeCompare(b.task.name);
    }).map(entry => Object.assign({}, entry.task, {section: section(entry.task)}));
}

function duration(ms) {
    const minutes = Math.round((ms || 0) / 60000);
    if (minutes < 60)
        return minutes + "min";
    const hours = Math.floor(minutes / 60);
    if (hours < 48)
        return hours + "h" + (minutes % 60 ? " " + minutes % 60 + "min" : "");
    return Math.floor(hours / 24) + "d";
}

function ago(time, now) {
    const minutes = Math.max(0, Math.round((now - time) / 60000));
    if (minutes < 1)
        return "agora";
    if (minutes < 60)
        return "há " + minutes + "min";
    if (minutes < 48 * 60)
        return "há " + Math.floor(minutes / 60) + "h";
    const days = Math.floor(minutes / 1440);
    return days < 60 ? "há " + days + "d" : "há " + Math.floor(days / 30) + " meses";
}

extends Reference
# Exact successful launch PID belongs only to this launcher/session.
# Stop request != child exit. Never kill, look up unrelated processes, or
# clear a still-live/unknown child even when its stop deadline has elapsed.
var pid=0
var closing={}
func launch(path,args):
    if pid>0 or not closing.empty():
        return -1
    var child=OS.execute(path,args,false)
    if child>0:
        pid=child
    return child
func live():
    return pid>0 and OS.is_process_running(pid)
func retire(folder,ready,now):
    if folder=="":
        return
    closing[folder]={"pid":pid,"deadline":now+(2000 if ready else 30000),"signaled":false,"expired":false}
    pid=0
    poll(now)
func poll(now):
    for folder in closing.keys():
        var row=closing[folder]
        # Only this invocation's known PID; positive reused PID conservatively
        # blocks restart. No process termination or unrelated file cleanup.
        if row.pid>0 and not OS.is_process_running(row.pid):
            closing.erase(folder)
            continue
        if row.pid>0 and not row.signaled and Directory.new().dir_exists(folder):
            var file=File.new()
            if file.open(folder.plus_file("stop"),File.WRITE)==OK:
                file.close()
                row.signaled=true
        if now>=row.deadline and not row.expired:
            row.expired=true
            push_warning("AI 辅助：旧模型进程未在期限内退出；未启动新进程。")
func timed_out():
    for row in closing.values():
        if row.expired:
            return true
    return false

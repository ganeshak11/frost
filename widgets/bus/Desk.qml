// Can the desktop be seen at all? While a maximised or full-screen window covers it, Frost's
// cards stop drawing and measuring; they pick up again the moment it is gone.
pragma Singleton
import QtQuick
import org.kde.taskmanager as TaskManager

QtObject {
    id: d
    property bool covered: false
    property TaskManager.VirtualDesktopInfo vd: TaskManager.VirtualDesktopInfo { id: vd }
    property TaskManager.ActivityInfo act: TaskManager.ActivityInfo { id: act }
    property TaskManager.TasksModel tasks: TaskManager.TasksModel {
        id: tasks
        groupMode: TaskManager.TasksModel.GroupDisabled; sortMode: TaskManager.TasksModel.SortDisabled
        filterByVirtualDesktop: true; virtualDesktop: vd.currentDesktop
        filterByActivity: true; activity: act.currentActivity
        onDataChanged: look.restart(); onCountChanged: look.restart(); onVirtualDesktopChanged: look.restart()
    }
    property Timer look: Timer {
        id: look; interval: 300; running: true
        onTriggered: {
            const M = TaskManager.AbstractTasksModel, is = (i, r) => tasks.data(tasks.index(i, 0), r) === true
            let c = false
            for (let i = 0; i < tasks.count && !c; i++) c = is(i, M.IsWindow) && !is(i, M.IsMinimized) && (is(i, M.IsMaximized) || is(i, M.IsFullScreen))
            d.covered = c
        }
    }
}

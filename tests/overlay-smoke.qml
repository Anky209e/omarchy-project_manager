import QtQuick
import QtQuick.Window
import Quickshell
import Quickshell.Io
import "plugin" as Plugin

ShellRoot {
  id: harness
  property int stage: 0
  property int ticks: 0
  property string chosenEditor: ""
  property var restored: null
  property var runner: null
  property var resumed: null

  FileView {
    id: launchLog
    path: Quickshell.env("HOME") + "/launches"
    watchChanges: true
    onFileChanged: reload()
  }
  property bool waitingForCapture: false

  function require(condition, message) {
    if (!condition) throw new Error(message)
  }
  function find(object, name) {
    if (object.objectName === name) return object
    var children = object.children || []
    for (var i = 0; i < children.length; i++) {
      var result = find(children[i], name)
      if (result) return result
    }
    return null
  }
  function countVisibleText(object, needle) {
    if (!object || !object.visible) return 0
    var count = (object.text !== undefined && String(object.text) === needle) ? 1 : 0
    var children = object.children || []
    for (var i = 0; i < children.length; i++)
      count += countVisibleText(children[i], needle)
    return count
  }
  function assertValidGroupHeaders(instanceRoot, context) {
    var list = find(instanceRoot, "resultList")
    require(list !== null && list.model !== null, context + ": resultList missing")
    var seen = {}
    var prevKey = null
    var ungroupedHeaders = 0
    for (var i = 0; i < list.model.count; i++) {
      var row = list.model.get(i)
      var key = row.groupName ? "g:" + row.groupName.toLowerCase() : "u:"
      if (row.showSection) {
        require(key !== prevKey, context + ": consecutive duplicate section header for " + key)
        require(!seen[key], context + ": repeated section header for " + key)
        seen[key] = true
        if (!row.groupName) ungroupedHeaders++
      }
      prevKey = key
    }
    require(ungroupedHeaders <= 1, context + ": multiple UNGROUPED section headers in model")
    var delegates = []
    var items = list.contentItem.children || []
    for (var j = 0; j < items.length; j++) {
      if (items[j] && items[j].projectIndex !== undefined && items[j].visible)
        delegates.push(items[j])
    }
    delegates.sort(function (a, b) { return a.y - b.y })
    for (var k = 1; k < delegates.length; k++) {
      require(delegates[k].y >= delegates[k - 1].y + delegates[k - 1].height - 0.5,
        context + ": overlapping list rows at index " + k)
    }
    require(countVisibleText(list.contentItem, "UNGROUPED") <= 1,
      context + ": duplicate visible UNGROUPED header in ListView")
  }
  function capture(name) {
    waitingForCapture = true
    window.contentItem.grabToImage(function(result) {
      result.saveToFile(Qt.resolvedUrl(name + ".png").toString().replace(/^file:\/\//, ""))
      waitingForCapture = false
    })
  }

  Window {
    id: window
    width: 1200
    height: 800
    visible: true
    color: "#101315"
    Plugin.ProjectManager { id: overlay; anchors.fill: parent }
  }
  Component { id: instance; Plugin.ProjectManager { anchors.fill: parent } }
  Timer {
    interval: 80
    repeat: true
    running: true
    onTriggered: {
      try {
        if (harness.waitingForCapture) return
        if (++harness.ticks > 150) throw new Error("Smoke test timed out at stage " + harness.stage)
        switch (harness.stage) {
        case 0:
          if (!overlay.preferencesLoaded || !overlay.scannedOnce) return
          overlay.open('{"filter":"Smoke project"}')
          harness.require(overlay.currentProject !== null, "No project discovered")
          overlay.togglePin()
          overlay.cycleEditor()
          harness.chosenEditor = overlay.currentProject.editorId
          harness.require(overlay.currentProject.pinned, "Pin did not update")
          overlay.runActionById("set-group")
          harness.find(overlay, "promptInput").insert(0, "Workbench")
          overlay.acceptPrompt()
          harness.require(overlay.currentProject.group === "Workbench", "Group did not update")
          harness.stage = 1
          return
        case 1:
          // Allow the atomic preference write to finish before creating a new instance.
          harness.restored = instance.createObject(window.contentItem)
          overlay.close()
          harness.stage = 2
          return
        case 2:
          if (!harness.restored.preferencesLoaded || !harness.restored.scannedOnce) return
          harness.restored.open("{}")
          harness.require(harness.restored.currentProject.pinned, "Pin did not persist")
          harness.require(harness.restored.currentProject.group === "Workbench", "Group did not persist")
          harness.require(harness.restored.currentProject.editorId === harness.chosenEditor, "Editor did not persist")
          harness.runner = harness.find(harness.restored, "taskRunner")
          harness.require(harness.runner !== null, "Task runner missing")
          harness.assertValidGroupHeaders(harness.restored, "grouped+ungrouped")
          // Add extra ungrouped projects, then inject a grouped project and verify
          // UNGROUPED stays single and non-overlapping across rebuilds.
          var baseProjects = harness.restored.projects.slice()
          var expanded = baseProjects.slice()
          for (var u = 0; u < 6; u++) {
            expanded.push({
              name: "Extra " + u,
              path: "/tmp/extra-" + u,
              type: "folder",
              typeLabel: "Folder",
              icon: "folder",
              editorId: "",
              group: "",
              git: { hasGit: false, dirty: false, branch: "", remoteUrl: "" },
              tags: [],
              pinned: false,
              tasks: []
            })
          }
          harness.restored.projects = expanded
          harness.restored.rebuild()
          harness.assertValidGroupHeaders(harness.restored, "many-ungrouped+one-group")
          var newGrouped = expanded.slice()
          newGrouped.push({
            name: "New Grouped Project",
            path: "/tmp/new-grouped",
            type: "node",
            typeLabel: "Node",
            icon: "node",
            editorId: "",
            group: "Beta",
            git: { hasGit: false, dirty: false, branch: "", remoteUrl: "" },
            tags: [],
            pinned: false,
            tasks: []
          })
          harness.restored.projects = newGrouped
          harness.restored.rebuild()
          harness.assertValidGroupHeaders(harness.restored, "after-adding-grouped-project")
          harness.restored.projects = baseProjects
          harness.restored.rebuild()
          harness.capture("projects")
          harness.stage = 3
          return
        case 3:
          harness.restored.runAction({kind: "task", label: "Smoke task", command: "echo hello; echo stderr >&2; exit 7", enabled: true})
          harness.require(harness.restored.mode === "output", "Task console did not open")
          harness.stage = 4
          return
        case 4:
          if (harness.runner.busy) return
          harness.require(harness.runner.state === "failed" && harness.runner.exitCode === 7, "Exit code not captured")
          harness.require(harness.runner.output.indexOf("hello") >= 0 && harness.runner.output.indexOf("stderr") >= 0, "Task output missing")
          harness.capture("task-output")
          harness.stage = 5
          return
        case 5:
          harness.runner.rerun()
          harness.stage = 6
          return
        case 6:
          if (harness.runner.busy) return
          harness.require(harness.runner.exitCode === 7, "Rerun failed")
          harness.restored.runAction({kind: "task", label: "Long task", command: "sleep 30 & echo ready; wait", enabled: true})
          harness.stage = 7
          return
        case 7:
          if (harness.runner.output.indexOf("ready") < 0) return
          var runningCommand = harness.runner.command
          harness.restored.close()
          harness.require(harness.runner.busy, "Closing the overlay stopped the task")
          harness.restored.open("{}")
          harness.restored.runAction({kind: "task", label: "Other", command: "echo should-not-run", enabled: true})
          harness.require(harness.runner.command === runningCommand, "A second task replaced the running task")
          harness.runner.cancel()
          harness.stage = 8
          return
        case 8:
          if (harness.runner.busy) return
          harness.require(harness.runner.state === "cancelled", "Task cancellation failed")
          harness.runner.output = ""
          harness.runner.pendingOutput = ""
          harness.runner.outputLimit = 100
          harness.runner.append("\x1b[31mred\x1b[0m")
          harness.runner.flush()
          harness.require(harness.runner.output === "red\n", "ANSI cleanup failed")
          harness.runner.append(new Array(200).join("x"))
          harness.runner.flush()
          harness.require(harness.runner.output.length <= 100 && harness.runner.truncated, "Output cap failed")
          harness.runner.append("\x1b]0;title\x07ok")
          harness.runner.flush()
          harness.require(harness.runner.output.indexOf("ok") >= 0 && harness.runner.output.indexOf("title") < 0, "OSC cleanup failed")
          harness.runner.outputLimit = 131072
          harness.restored.mode = "list"
          harness.restored.focusArea = "actions"
          harness.restored.setFilter("no-matching-project")
          harness.require(harness.restored.focusArea === "projects", "Filtering did not focus project list")
          harness.require(harness.restored.displayProjects.length === 0, "Empty search failed")
          harness.require(harness.restored.emptyActions.length >= 5, "Empty search quick actions missing")
          harness.restored.openPrompt("new-project", "New project name")
          harness.capture("empty-prompt")
          harness.stage = 9
          return
        case 9: {
          var input = harness.find(harness.restored, "promptInput")
          harness.require(input !== null && input.activeFocus, "Prompt input did not get focus")
          input.insert(0, "bad/name")
          harness.restored.acceptPrompt()
          harness.require(harness.restored.mode === "prompt" && harness.restored.promptError.length > 0, "Invalid prompt did not stay open with error")
          input.selectAll()
          input.remove(input.selectionStart, input.selectionEnd)
          harness.require(harness.restored.promptError === "", "Prompt error did not clear on edit")
          input.insert(0, "Project name")
          input.select(0, 7)
          input.remove(input.selectionStart, input.selectionEnd)
          harness.require(harness.restored.promptText === " name", "Prompt editing did not update the value")
          harness.require(harness.restored.promptOptions.some(option => option.addFolder),
            "New project prompt missing Add existing folder option")
          // Trigger Add existing folder flow using HOME directory (known existing folder)
          harness.restored.selectPromptOption(harness.restored.promptOptions.findIndex(option => option.addFolder))
          harness.require(harness.restored.promptKind === "add-folder", "Did not switch to add-folder prompt")
          harness.restored.submitAddFolder(harness.restored.home)
          harness.stage = 10
          return
        }
        case 10: {
          if (harness.restored.mode === "prompt" || !harness.restored.projects.some(p => p.path === harness.restored.home)) return
          harness.require(harness.restored.currentProject && harness.restored.currentProject.path === harness.restored.home,
            "Added folder project was not selected")
          harness.require(harness.restored.currentProject.manual === true, "Added folder not marked manual")
          harness.restored.runActionById("remove-manual")
          harness.require(!harness.restored.projects.some(p => p.path === harness.restored.home),
            "Remove added project action failed")
          var hiddenInput = harness.find(harness.restored, "promptInput")
          harness.require(window.activeFocusItem !== hiddenInput, "Focus stayed trapped on hidden promptInput")
          harness.restored.setFilter("Second project")
          harness.restored.runActionById("set-group")
          harness.require(harness.restored.promptOptions.length === 1
            && harness.restored.promptOptions[0].label === "Workbench", "Existing group missing")
          harness.restored.movePromptSelection(1)
          harness.restored.acceptPrompt()
          harness.require(harness.restored.currentProject.group === "Workbench", "Existing group was not assigned")
          harness.restored.setFilter("workbench")
          harness.require(harness.restored.displayProjects.length === 2, "Group search failed")
          harness.restored.setFilter("Smoke project")
          harness.restored.savePreference(harness.restored.currentProject.path, "editor", "smoke")
          harness.restored.runActionById("workspace", true)
          harness.require(harness.restored.promptKind === "workspace-setup", "Workspace setup did not open")
          var choices = harness.restored.promptOptions
          harness.restored.selectPromptOption(choices.findIndex(option => option.value === "Start"))
          harness.restored.selectPromptOption(choices.findIndex(option => option.value === "Test"))
          harness.restored.selectPromptOption(choices.findIndex(option => option.save))
          harness.require(harness.restored.currentProject.workspace.tasks.join(",") === "Start,Test",
            "Workspace tasks were not saved")
          harness.restored.runActionById("workspace")
          harness.require(!harness.restored.opened, "Workspace did not dismiss the overlay")
          harness.stage = 11
          return
        }
        case 11: {
          var log = launchLog.text()
          if (!log.includes("editor:") || !log.includes("workspace-start") || !log.includes("workspace-test")) return
          harness.resumed = instance.createObject(window.contentItem)
          harness.resumed.open('{"resume":true}')
          harness.require(!harness.resumed.opened, "Resume showed the overlay")
          harness.stage = 12
          return
        }
        case 12:
          if (launchLog.text().split("editor:").length !== 3) return
          harness.require(!harness.resumed.opened, "Resume did not open the saved editor directly")
          console.log("SMOKE PASS: preferences, groups, prompts, managed tasks, workspace launch and resume")
          Qt.quit()
          return
        }
      } catch (error) {
        console.log("SMOKE FAIL: " + error)
        Qt.quit()
      }
    }
  }
}

#pragma once
#include <QString>

// The ready-made download is one file (an AppImage) that is mounted in a temporary folder while it runs, so "where is this program"
// has two answers. Its start script (packaging/AppRun) sets ASHERONWEB_RUN and ASHERONWEB_FILE. A normal install has neither.
namespace Portable {
bool on();
QString run();  // to start this program again while it runs
QString file(); // to start it later: for menu entries
void settle(const QString &menu, const QString &icons); // makes or renews the entry in the Start menu, as nothing was installed

// Chromium keeps web pages in a sandbox, which needs user namespaces. Ubuntu refuses those to programs it does not know. The answer
// is a line of permission for this one file, never a browser without a sandbox.
enum class Sandbox { Fine, NeedsProfile, Off };
Sandbox sandbox();
QString profile(const QString &file); // for AppArmor; empty if the path has characters that mean something there
bool allow();                         // asks for the password of the PC, through its own window
}

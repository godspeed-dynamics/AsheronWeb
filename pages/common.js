"use strict";
const $ = id => document.getElementById(id);
// Answers come wrapped in a list, because a bare true or number is not a JSON document to Qt.
const get = async what => (await (await fetch("/api/" + what)).json())[0];
const send = async (what, body = {}) => { try { return (await (await fetch("/api/" + what, { method: "POST", body: JSON.stringify(body) })).json())[0]; } catch { return null; } };

// Builds elements; text is always text, never markup.
function make(tag, props = {}, ...children) {
  const e = Object.assign(document.createElement(tag), props);
  e.append(...children.filter(c => c != null));
  return e;
}
const isWeb = url => /^(https?|file):\/\//.test(url);
const site = url => { try { return new URL(url).hostname.replace(/^www\./, "") || url; } catch { return url; } };
const time = d => d.toLocaleTimeString("en-US", { hour: "numeric", minute: "2-digit" });

# AI apps

What AI apps can ask Pursefolk, and the program that they start for it. AI apps such as Claude Desktop, Claude
Code and Codex call that an MCP server, after the Model Context Protocol.

## How a question gets to the ledger

    AI app  →  pursefolk-mcp  →  AgentHost in the open app  →  AnswerAgent  →  the ledger
            stdin and stdout      a port of this computer       packages/views

1. The person connects an AI app in Pursefolk, and copies what it shows into the settings of that app. That is the
   path of `pursefolk-mcp` and a connection code, in the variable `PURSEFOLK_CONNECTION`.
2. The AI app starts `pursefolk-mcp` by itself, and keeps it running. It starts also if Pursefolk is closed.
3. For each question it connects to the open app over the loopback address. Both show that they know the
   secret in the code, without sending it.
4. The app gives the question to `AnswerAgent`, which checks what the person allowed, writes it into the record and
   only then answers. No rule about that is anywhere else, least of all here.

If Pursefolk can't be reached, or doesn't know the agent, the answer to the question is a sentence that says what
the person can do. The AI app passes it on.

**This package knows nothing about ledgers.** It depends on `crypto` alone, so that the program can't open one,
whatever happens to it. Never let it depend on `ledger` or on SQLite.

| In `lib/src/` | |
| --- | --- |
| `access.dart`, `tools.dart` | What a person can allow, and what an agent can ask for. Their names are in ledgers, so they never change. A tool can be allowed by any one of several |
| `connection.dart` | The code with the port, the id and the secret of an agent |
| `host.dart` | The side of the app |
| `host_client.dart` | The side of the program, and what it says if there is trouble |
| `wire.dart`, `lines.dart` | What the two say to each other |
| `mcp.dart` | The Model Context Protocol, by hand, because it needs only a small part of it |
| `program.dart` | `pursefolk-mcp` itself, which `bin/pursefolk_mcp.dart` runs |

## Between the program and the app

Lines of JSON in UTF-8, over TCP to 127.0.0.1. **Each question has a connection of its own.** So there is nothing to
restore when the app was closed, and cancelling is hanging up.

| | Who | What | At most |
| --- | --- | --- | --- |
| 1 | Agent | `{"pursefolk":1,"agent":"<id>","nonce":"<32 random bytes>"}` | 1 KB |
| 2 | App | `{"nonce":"<32 random bytes>","proof":"<hex>"}` | 1 KB |
| 3 | Agent | `{"proof":"<hex>"}` | 1 KB |
| 4 | Agent | `<signature> {"tool":"get_net_worth","arguments":{}}` | 1 MB |
| 5 | App | `<signature> {"text":"…","isError":false}` | 32 MB |

A proof is the HMAC-SHA256, with the secret of the agent, of these parts: `pursefolk agents`, the version of this
format, `host proof` or `agent proof`, the port, the id, and both nonces. Each part comes after its length in four bytes.
With `question` and `answer` in the third place it gives the keys for the signatures, which are HMAC-SHA256
of the JSON as it was sent.

- **The app shows first that it knows the secret.** A program that has taken the port learns the id, and nothing else.
- **An agent that isn't known gets an answer too,** made with a random secret. So nobody can find out which ids there are.
- **The port is in the proof,** so a program at another port can't pass everything on to the app and read along.
- **The signatures count for one connection and one direction.** With one message in each, there is nothing to count,
  repeat or swap.
- The app looks the secret up again for each question, also after it waited behind others. It answers one question
  of an agent after the other, and lets 16 wait.
- An agent can read 2,000 times, suggest 10,000 times and make 10,000 changes a day, until the person changes what it may do, and have 32
  connections. The record keeps what each agent read, suggested and was refused
  up to a size of its own, so nobody can ask until something that they or another did is gone. What was changed,
  allowed or given as a whole ledger always stays.
- Who hasn't shown who they are has 10 seconds. If there are 32 like that, the oldest is thrown out, not the new one.

If this format changes, raise `wireVersion`. The program comes with the app, but an AI app can still be running the one
from before an update.

## What this doesn't protect against

- **Programs under the same account.** They can read the settings of the AI app, and the secret in them. They could also
  look at the screen. Whoever has the secret gets what the person allowed that agent, and is in the record under its name.
- **An administrator of the computer.** What goes over the loopback address is signed, but not encrypted.
- **The AI app itself.** It can pass on whatever it gets, and most send it to a service. The name of an agent is only what
  the person called it.
- **Text that wants to mislead an AI app,** in payees, notes and bank files. `agentInstructions` tells it not to follow such
  text, but only what isn't allowed is really out of its reach.
- **An old copy of the ledger’s file.** It has the agents that were connected then, so whoever puts one back has to look
  at Agents. Their access still ends when it was to end.
- **Somebody who wants to be in the way.** Any program on the computer can take the port before Pursefolk starts, or connect
  again and again. Then agents get no answers, and nobody gets anything else.

## The protocol of AI apps

`McpServer` speaks version 2026-07-28, in which each request stands for itself, and the older ones that begin with
`initialize`: 2025-11-25, 2025-06-18, 2025-03-26 and 2024-11-05. It has tools and nothing else. They are the same for every
agent, and one that isn't allowed says so when it is used, because AI apps keep the list.

What is wrong with a request is an error of the protocol. What goes wrong with a tool, a refusal among it, is an
answer with `isError`, which the AI app shows to its model.

## Try it

    dart test                                                  # in this folder
    dart compile exe bin/pursefolk_mcp.dart -o /tmp/pursefolk-mcp

With the demo ledger on Linux, from the workspace. On a Mac, use `/private/tmp` and `flutter build macos`, as the README of
the app says:

    dart run packages/views/tool/make_demo.dart /tmp/demo
    (cd app && flutter build linux --debug)
    PURSEFOLK_LEDGER=/tmp/demo/demo.fin app/build/linux/x64/debug/bundle/pursefolk

Open Agents there, connect an AI app, and do what it says. Without an AI app, choose “Another app”, and ask by hand:

    export PURSEFOLK_CONNECTION=pf1.…
    (echo '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-11-25"}}'
     echo '{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"get_net_worth"}}'
     sleep 1) | app/build/linux/x64/debug/bundle/pursefolk-mcp

It ends as soon as nothing comes in any more, so the `sleep` is for the answer.

## How it comes with the app

It has to be where the app looks for it, because that path is in the settings of AI apps.

| | Where | Put there by |
| --- | --- | --- |
| Linux | Beside the app: `pursefolk-mcp` | `app/linux/runner/CMakeLists.txt` |
| `.deb` | `/usr/lib/pursefolk/pursefolk-mcp`, with a link to it in `/usr/bin` | `app/tool/package_linux.py` |
| Mac | `Contents/Helpers/pursefolk-mcp` in the app | `app/tool/mac_mcp.sh`, a build phase of the Mac project |

Phones don't have it. Never strip the program, because its code comes after what the system knows of it.

### Try this on a Mac

On 28 December 2026 the trial below worked on a Mac with an Apple processor, signed with a Developer ID, without and
with a sandbox. Not when a program in a sandbox itself starts it. Nothing is notarized, and no AI app has been tried yet.

Under the hardened runtime macOS stops a program that Dart compiled as soon as it starts, unless it may use
`allow-unsigned-executable-memory`. So it has that in `McpDownload.entitlements`, and in `Mcp.entitlements` for the App Store.

Begin with `sh tool/mac_mcp_trial.sh` in `app`. It builds only the program, without and with a sandbox of its own, and
asks a stand-in for the app through each. If that fails, nothing below can work. Then, with the app:

1. `flutter build macos --debug`, and `--release`. Each should have the program, and
   `Contents/Helpers/pursefolk-mcp --version` in it should say its version. The release signed with
   a Developer ID did on 28 December 2026. Try it again after a new version of Dart or macOS.
2. `codesign --verify --deep --strict --verbose=2` on the app, and `codesign -d --entitlements - --verbose=4` on the
   program. It should show the identity of the app, `runtime`, and only the entitlement above.
3. Notarize a release, download it as a person would, and start the program from a terminal and from Claude Desktop. No
   question should come up.
4. With the sandboxed app open, connect Claude Desktop and ask it something. Then close the app, lock it, disconnect the
   agent, and ask each time.
5. Replace the app by a newer one while Claude Desktop runs.

Two things aren't settled:

- **One program runs on one kind of processor.** `dart compile exe` on a Mac compiles only for the processor of that Mac, and
  Dart can't start from a file with two of them. A release for both kinds, which Flutter makes, has the program only
  for the one it was built on, and the build warns about that. An Intel Mac needs an app that was built for it.
- **Whether the App Store takes the program.** In a sandbox it works in the trial. See below.

### Two ways to people: a download and the App Store

A download is signed with a Developer ID and notarized, and its program has no sandbox. The App Store wants one for every
program in an app, so there it is built with a build setting:

    FLUTTER_XCODE_PURSEFOLK_MCP_SANDBOX=YES flutter build macos --release

Then `tool/mac_mcp.sh` puts it into a small bundle, `Contents/Helpers/pursefolk-mcp.app`, because a sandbox needs the name
in an `Info.plist`. A link to it is at the path above, so AI apps are set up alike. `Mcp.entitlements` lets it connect, and
start at all, as above. It has a sandbox of its own and doesn't inherit one, because AI apps start it, and not Pursefolk.

What can still go wrong, and only a Mac or Apple can tell:

- **An AI app that is in a sandbox itself** may not be able to start it: a program can't leave the sandbox of what started it for
  another. In the trial it failed, and Claude Desktop, Claude Code, Codex, LM Studio and Jan have to be tried with the
  real thing. The steps for LM Studio and Jan are from their documentation, so check those too.
- **The review** may object to a program that other apps start. Ask early, with a build in TestFlight.

If it can't work, the App Store's Pursefolk comes without agents, or AI apps that can do so connect to it over HTTP on this Mac,
without a program.

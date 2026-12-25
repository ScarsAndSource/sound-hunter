# Playing with real people

## How people get into the same game

Roblox runs the servers and puts people together. There is no room code, and the game does not need one. The browser version (`play/index.html`) is one person with bots, on one
machine: good for the feel of it, useless for testing people.

| Stage | Who can get in | What it takes |
| --- | --- | --- |
| 1. Studio, *Server & Clients* | You, as up to 8 players at once | Nothing |
| 2. *File > Invite early testers* | Up to 10 friends on your Roblox friends list, on their own phones | The game published (private is fine), and an age check on your account |
| 3. Released, audience *Friends* | All your Roblox friends | An account at least 2 days old, an age check, the content question |
| 4. Released, *Public* | Strangers aged 16 and up | The same. Reaching anybody younger needs age verification |
| Private server | Whoever the owner lets in: the nearest thing to a room | The game public, *Audience > Advanced Settings > Allow private servers*, *Requires Robux* off |

Set the maximum server size to **8**. A ninth person watches until the next round. Rules last read on 26 December 2026 in Roblox's
[publishing](https://create.roblox.com/docs/production/publishing/publish-games-and-places), [testing](https://create.roblox.com/docs/studio/testing-modes) and [private server](https://create.roblox.com/docs/production/monetization/private-servers) pages.

## How it scales

- Every server is its own school with its own Listener. A thousand players are about 125 servers, and none of them know about each other.
- One to five people: bots fill up to six. Six or more: no bots. Somebody who joins in the first `Config.Players.LateJoin` seconds takes a bot's place at once.
- People are only sent what they could hear, so eight people cost little more than two.

## Who it goes for

1. **In reach:** the nearest one, whoever joined first.
2. **Heard:** the best mix of loud, recent and near. It leans a little towards whoever it has spent the least time on.
3. **Already following somebody:** only somebody running within `Distract` studs, or a bottle, changes its mind.
4. **Standing over somebody:** a walking step, a swing or a clap within `Beside` studs from anybody else, and it turns to them. They get the same chance to stand still.
5. **Afterwards** it leaves that person alone for a while, longer each time.

## Cases, and the test for each

| | Case | Before | Now |
| --- | --- | --- | --- |
| M1 | Two people in reach | Took whoever had joined the server first | The nearest |
| M2 | Two walkers, one nearer | Untested | Follows the nearer, does not dither |
| M3 | Somebody runs past while it follows another | Ignored them | Goes after the runner |
| M4 | Dancing about beside it while it stands over somebody | Free | It turns to you |
| M5 | Hitting the person it is standing over | Free | You are next |
| M6 | The person it is after leaves the game | Untested | Goes back to its rounds |
| M7 | Two people in one cupboard | Untested | It finds the one who fidgets |
| M8 | One person's peak gives everybody else a dull rest | It kept away from everybody | It leaves the frightened one and visits the bored one |
| M9, M16 | One person gets all the attention | Leant by join order | Shared out. A full round of eight is played and measured |
| M10 | Two people at one door | Blamed whoever joined first | Blames the nearest |
| M11, M15 | Slow phone connection (0.36 s, a tenth of messages lost) | You stopped in time and died anyway | Its patience grows with your lag, up to `MaxLag` |
| M12 | A stranger joins just after the start | Watched for up to five minutes | Takes a bot's place, far from everybody. Dying and rejoining does not work |
| M13 | Pay for late joiners | Would have been paid from the start of the round | Only for the time played |
| M14 | Eight people start | Untested | Never within 20 studs of each other, and traffic stays small |
| M17 | Replay after a multi-person chase | The Listener froze in its newer behaviours | Drawn where it was |

They are in `tests/server/arena.test.luau`, `tests/sim/people.test.mjs` and `tests/meta/services.test.luau`: `node tools/test.mjs M12` runs one. Older tests in the same files cover ten people in one server, leaving in
every phase, cheating and floods.

## What only people can tell you

The script for a session, the questions and a table for notes are in [`playtest.md`](playtest.md).

Watch without helping. Write down the moment, not the opinion.

- [ ] Phone: do they find crouch, clap and strike without being told? Does a thumb cover anything?
- [ ] Phone: does it stay smooth when three people clap at once, and in the rain?
- [ ] First DO NOT MOVE: do they stop, or run?
- [ ] Do they notice the extra footstep? Do they turn round?
- [ ] Do they find a cupboard by themselves in the first two rounds?
- [ ] Do friends on a voice call spoil it by telling each other where it is, or does that make it better?
- [ ] How long do they stay after dying first? This is the thing most likely to lose people.
- [ ] Do they press Rematch?

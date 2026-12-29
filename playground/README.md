# The online playground

Studio in the browser, with nothing to install: a page with the examples. Opening one starts a small Linux
machine for that visitor on [Vercel Sandbox](https://vercel.com/docs/sandbox/concepts), with all of Studio on it, so
the model and the code both change each other as they do on your own computer.

- `Dockerfile` makes the machine: Swift, Studio, and the examples already compiled, each opened once by `warm.sh`
- `start.sh` starts Studio on it, with one example open
- `check.sh` tries the cube on it with 2 cores and no internet, and says how long each kind of edit takes
- `version.sh` tells which code a machine is made from
- `site` is the page, and `limits.js` in it says how much it can be used. `build.js` prepares the machine on Vercel and
  tries it, `api/start.js` starts one for an example, and `api/stop.js` stops it when its visitor leaves

A visitor's Swift code can do anything on the machine it runs on. So each has one of their own, with no way out to the
internet and no secrets, which is gone after ten minutes. `STUDIO_HOST` tells Studio the machine's address: without it, it
answers on `localhost` only. With it Studio has no Ask, so no visitor's API key is ever on such a machine,
and no tests or other folders to open.

## How it gets on Vercel

Vercel is connected to this repository, with `playground/site` as the project's root directory:

1. `make playground` makes the machine on your computer, and publishes it in the release called `playground`, in a file
   named after the code it is made from (`version.sh`). It needs Apple's
   [container](https://github.com/apple/container/releases), and `gh`, signed in. The machine is for arm64, as a Mac is, so
   nothing is emulated
2. Push a branch called `playground-…`. Vercel takes the file of that code, unpacks it in a sandbox, keeps a snapshot, and
   starts one to try it. If you push first, it waits 25 minutes for the file. The branch has its own address, which only
   the owner of the Vercel project can open
3. Merge it. `main` has the [public address](https://letcad-playground.vercel.app)

A change of the page alone needs no new machine. When Studio's code changed on `main` and there is no file for it, the
public page keeps the machine it has: run `make playground` on `main` to give it the new one, then deploy again on Vercel.
Other branches are not deployed.

## What it can cost

`limits.js` says how much all visitors together, and each of them, can use in 24 hours. Together that is 200 minutes, which
is 400 GB-hours of memory in 30 days. Vercel's free plan has 420 a month, and 5 hours of processor time. It never charges:
when either is used up it starts no more machines until they are renewed. On the Pro plan the most it could cost is about
$35 a month, with every processor busy all the time.

To try the machine yourself, with Docker on Linux for arm64:

```bash
docker build --platform linux/arm64 -f playground/Dockerfile -t letcad-playground .
docker export "$(docker create letcad-playground)" | gzip > machine.tar.gz
playground/check.sh machine.tar.gz
```

## Later

- The examples shown as ready-made models, with a machine only from the first edit
- Ask, which needs a way to use a visitor's key without keeping it on the machine

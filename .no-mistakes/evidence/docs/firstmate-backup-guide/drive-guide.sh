#!/usr/bin/env bash
# Runs the commands printed in docs/backup-restore.md, verbatim (only <placeholders> and the
# clone URL are substituted), against real firstmate checkouts in a throwaway HOME.
set -u
WT=$1; L=$2; export HOME=$L/user; mkdir -p "$HOME"
unset FM_HOME FM_ROOT_OVERRIDE
git config --global user.email t@example.invalid; git config --global user.name t; git config --global init.defaultBranch main
fails=0
say(){ printf '\n##### %s\n' "$*"; }
ok(){ if eval "$2"; then echo "PASS  $1"; else echo "FAIL  $1"; fails=$((fails+1)); fi; }
python3 - "$WT/docs/backup-restore.md" "$L" <<'PY'
import re,sys,textwrap
t=open(sys.argv[1]).read()
for i,b in enumerate(re.findall(r'^ *```sh\n(.*?)^ *```$',t,re.S|re.M)): open(f'{sys.argv[2]}/b{i}.sh','w').write(textwrap.dedent(b))
PY
# doc N [sed-expr]: show and run documented block N in the current folder
doc(){ sed -e "${2:-}" "$L/b$1.sh" > "$L/run.sh"; sed 's/^/  $ /' "$L/run.sh"; bash "$L/run.sh" 2>&1; }

# published code -> upstream repo standing in for the GitHub URL
UP=$L/upstream; mkdir -p "$UP"; git -C "$WT" archive HEAD | tar -x -C "$UP"
(cd "$UP" && git init -q && git add -A && git commit -qm code)
FM=$HOME/firstmate; SM=$HOME/mates/design
URL="s#https://github.com/kunchenguid/firstmate.git#$UP#"
say "Fixture: a used firstmate home with projects, tasks and a second mate"
git clone -q "$UP" "$FM"; git clone -q "$UP" "$SM"
mkdir -p "$FM"/{data,config,state,projects}; cd "$FM"
for r in app tool; do git init -q --bare "$L/$r.git"; git clone -q "$L/$r.git" projects/$r 2>/dev/null; (cd projects/$r; echo "$r" >f; printf '.env\n' >.gitignore; git add -A; git commit -qm "$r base"; git push -q origin main); done
git init -q projects/my-notes; (cd projects/my-notes; echo n1 >n; git add n; git commit -qm "note one")
printf -- '- app [direct-PR] - app (added 2026-01-01)\n- tool [direct-PR] - tool (added 2026-01-01)\n- my-notes [local-only] - notes (added 2026-01-01)\n' > data/projects.md
echo "Captain prefers tea" > data/captain.md; echo "tmux" > config/backend; echo "TOKEN=synthetic" > .env
echo '{"run":"live"}' > state/worker.meta
tasks-axi add tea-kettle-a1 "Fix the kettle" --kind ship >/dev/null
FM_SECONDMATE_CHARTER='Own design work' FM_SECONDMATE_SCOPE='design' bin/fm-home-seed.sh design "$SM" app 
mkdir -p "$SM/config" "$SM/state"; (cd "$SM"; tasks-axi add logo-b2 "Draw the logo" --kind ship >/dev/null)

say "S1 step 2: the unpushed-work check"
( cd projects/app; git init -q --bare "$L/gate.git"; git remote add no-mistakes "$L/gate.git"
  git checkout -qb gate-only; echo g>g; git add g; git commit -qm GATEONLY; git push -q no-mistakes gate-only; git fetch -q no-mistakes; git checkout -q main
  git checkout -q --detach; echo d>d; git add d; git commit -qm DETACHED
  echo s>>f; git stash push -q -m STASHED; echo u>UNTRACKED )
doc 0 | tee "$L/o"
sect(){ awk -v s="== projects/$1/" '$0==s{p=1;next}/^== /{p=0}p' "$L/o"; }
for w in GATEONLY DETACHED STASHED UNTRACKED; do ok "check reports $w work in app" "sect app | grep -q $w"; done
ok "fully pushed project prints nothing" '[ -z "$(sect tool)" ]'
ok "local-only project's commit is listed" 'sect my-notes | grep -q "note one"'

say "S2 steps 3-4: backup of main home (plus local-only project), then of the second mate, then main again"
doc 1; cat data/project-remotes.txt
doc 2 's#data config#data config projects/my-notes#'
(cd "$SM"; doc 1; doc 2 's#backup-main#backup-design#')
A=$(ls "$HOME"/firstmate-backup-main-*.tar.gz); ASUM=$(sha256sum <"$A"); D=$(ls "$HOME"/firstmate-backup-design-*.tar.gz)
sleep 1.1; doc 2 >/dev/null
ls -l "$HOME"/*.tar.gz | sed "s#$L#LAB#"; tar -tzf "$A" | grep -v /.git/ ; echo --; tar -tzf "$D"
ok "archives are readable only by the user" '[ -z "$(find "$HOME" -name "*.tar.gz" ! -perm 600)" ]'
ok "three separate archives; the first main archive is unchanged" '[ $(ls "$HOME"/*.tar.gz|wc -l) = 3 ] && [ "$(sha256sum <"$A")" = "$ASUM" ]'
ok "archive holds data, config, .env, local-only project; not state or pushed projects" 'tar -tzf "$A">$L/t; grep -q data/captain.md $L/t && grep -q ^config/ $L/t && grep -qx .env $L/t && grep -q projects/my-notes/n $L/t && ! grep -qE "^state|projects/(app|tool)/" $L/t'
ok "second mate archive holds both identity files" 'tar -tzf "$D">$L/t; grep -qx .fm-secondmate-home $L/t && grep -qx .fm-secondmate-parent $L/t'

say "S3: computer lost; restore into fresh clones at the same paths, second mate included"
mkdir "$L/lost"; mv "$FM" "$L/lost/fm"; mv "$SM" "$L/lost/sm"; cd "$HOME"
doc 3 "$URL;s#<your-firstmate-folder>#$FM#"
doc 4 "s#~/firstmate-backup-main-<date-time>.tar.gz#$A#;s#<your-firstmate-folder>#$FM#"
clone_projects(){ mkdir -p projects; while read -r n u; do [ -n "$u" ] && [ ! -e projects/$n ] && git clone -q "$u" "projects/$n"; done < data/project-remotes.txt; }
(cd "$FM"; clone_projects; ls projects)
SMP=$(grep -o 'home: [^;)]*' "$FM/data/secondmates.md" | head -1 | cut -c7-); echo "registry home: $SMP"
doc 3 "$URL;s#<your-firstmate-folder>#$SMP#"
doc 4 "s#~/firstmate-backup-main-<date-time>.tar.gz#$D#;s#<your-firstmate-folder>#$SMP#"
(cd "$SMP"; clone_projects; ls projects)
cd "$FM"
ok "firstmate accepts the second mate registry after restore" 'bin/fm-home-seed.sh validate'
tasks-axi list; ok "tasks CLI lists the restored task" 'tasks-axi list | grep -q tea-kettle-a1'
ok "second mate's own task is back" '(cd "$SMP"; tasks-axi list) | grep -q logo-b2'
ok "project modes resolve from restored registry" '[ "$(bin/fm-project-mode.sh app)" = "direct-PR off" ] && bin/fm-project-mode.sh my-notes | grep -q local-only'
ok "local-only project history is intact" 'git -C projects/my-notes log --oneline | grep -q "note one"'
ok "git sees a clean checkout after restore" '[ -z "$(git status --short)" ]'
bin/fm-bearings-snapshot.sh --json > "$L/snap.json" 2>"$L/snap.err"; echo "bearings exit $?"; head -c 1500 "$L/snap.json"; head -5 "$L/snap.err"
ok "bearings snapshot shows restored task and second mate" 'grep -q tea-kettle-a1 $L/snap.json && grep -q design $L/snap.json'

tasks-axi add handoff-d4 "Poster" --kind ship >/dev/null
mkdir "$L/tm"; export TMUX_TMPDIR=$L/tm
mv "$SMP/.fm-secondmate-home" "$SMP/.fm-secondmate-parent" "$L/"
r=$(bin/fm-backlog-handoff.sh design handoff-d4 2>&1); echo "without identity files: $r"
ok "without the identity files firstmate does not recognize the mate home" 'grep -q "not a seeded secondmate home" <<<"$r"'
mv "$L/.fm-secondmate-home" "$L/.fm-secondmate-parent" "$SMP/"
r=$(bin/fm-backlog-handoff.sh design handoff-d4 2>&1); echo "with identity files: $r"
ok "with them restored, firstmate hands a task to the mate (no mate agent is running, so only its wake-up is undelivered)" '(cd "$SMP"; tasks-axi list) | grep -q handoff-d4'

say "S4: restore over a home whose records have moved on"
tasks-axi add newer-task-c3 "Created after the backup" --kind ship >/dev/null; echo "Captain now prefers coffee" > data/captain.md
echo newer > data/only-new.md; mkdir -p state; echo live > state/now.meta
(cd projects/my-notes; echo n2>>n; git commit -qam "NEWER note two")
manifest(){ (cd "$FM"; find data config state .env projects/my-notes -type f -exec sha256sum {} + | sort -k2); }
manifest > "$L/before"
MV='s#\.fm-secondmate-parent; do#.fm-secondmate-parent projects/my-notes; do#'
doc 5 "$MV"; OLD=$(ls -d "$HOME"/firstmate-before-restore-*)
ok "nothing left behind for the archive to overwrite" '! ls -d data config state .env projects/my-notes 2>/dev/null'
ok "moved folder is private and outside the checkout; git clean" '[ "$(stat -c %a "$OLD")" = 700 ] && [ -z "$(git status --short)" ]'
doc 4 "s#~/firstmate-backup-main-<date-time>.tar.gz#$A#;s#<your-firstmate-folder>#$FM#"
ok "restored side is purely the backup (no mix)" 'grep -q tea data/captain.md && [ ! -e data/only-new.md ] && [ ! -e state/now.meta ] && ! tasks-axi list | grep -q newer-task-c3'
ok "newer records and newer local-only commit survive whole in the old folder" 'grep -q coffee "$OLD/data/captain.md" && grep -q newer-task-c3 "$OLD/data/backlog.md" && git -C "$OLD/projects/my-notes" log --oneline | grep -q NEWER'
diff -rq "$OLD/data" data

say "S5: undo the restore as documented"
sleep 1.1; doc 5 "$MV" >/dev/null
(cd "$OLD"; for p in data config state .env projects/my-notes; do mv "$p" "$FM/$p"; done)
manifest > "$L/after"
ok "home is byte-for-byte what it was before the restore" 'cmp "$L/before" "$L/after"'
ok "tasks CLI shows the newer task again" 'tasks-axi list | grep -q newer-task-c3'

say "S6 contrast: ignoring the warning and extracting on top"
tar -xzf "$A" -C "$FM"
ok "extracting on top really does mix histories, as the page warns" 'grep -q tea data/captain.md && [ -e data/only-new.md ] && ! tasks-axi list | grep -q newer-task-c3'
say "RESULT: $fails failed check(s)"; exit $((fails>0))

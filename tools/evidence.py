# SPDX-License-Identifier: GPL-3.0-or-later
"""Private evidence for tools/check. Use only the recorded inputs from a trusted run."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
from xml.etree import ElementTree


def digest(path):
    h = hashlib.sha256()
    with path.open('rb') as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b''):
            h.update(block)
    return h.hexdigest()


def source():
    def git(*args):
        result = subprocess.run(['git', '--no-optional-locks', *args], check=True, capture_output=True)
        if result.stderr:
            raise ValueError('incomplete Git output')
        return os.fsdecode(result.stdout).removesuffix('\n')

    def records(*args):
        data = git(*args)
        if data and not data.endswith('\0'):
            raise ValueError('incomplete Git output')
        return data.split('\0')[:-1]

    edits = records('status', '--porcelain=v1', '-z', '--no-renames', '--untracked-files=all')
    changes = {}
    executable_edits = []
    for item in edits:
        path = Path(item[3:])
        if 'D' in item[:2] and not path.exists() and not path.is_symlink():
            continue
        if not path.is_file() or path.resolve() != Path.cwd() / path:
            raise ValueError('unsupported source edit')
        changes[item[3:]] = digest(path)
        if path.stat().st_mode & 0o100:
            executable_edits.append(item[3:])
    # Only the worktree column can explain a difference from the staged blob.
    unstaged = {item[3:]: item[1] for item in edits}
    entries = records('ls-files', '-v', '--stage', '-z')
    # Cross-check coverage even when a truncated listing ends on a record boundary.
    index = git('ls-files', '--stage', '-z')
    if not entries or ''.join(entry[2:] + '\0' for entry in entries) != index:
        raise ValueError('incomplete Git output')
    expected = set(records('ls-tree', '-r', '--name-only', '-z', 'HEAD'))
    for item in edits:
        if item[0] == 'A' or item[:2] == ' A':
            expected.add(item[3:])
        elif item[0] == 'D':
            if item[3:] not in expected:
                raise ValueError('incomplete Git output')
            expected.remove(item[3:])
    if expected != {entry.partition('\t')[2] for entry in entries}:
        raise ValueError('incomplete Git output')
    for entry in entries:
        meta, name = entry.split('\t', 1)
        tag, mode, blob, stage = meta.split()
        if tag != 'H':
            raise ValueError('hidden index entry')
        path = Path(name)
        if stage != '0' or mode not in ('100644', '100755') or path.resolve() != Path.cwd() / path:
            raise ValueError('unsupported index entry')
        if unstaged.get(name) == 'D' and not path.exists():
            continue
        if not path.is_file():
            raise ValueError('hidden worktree edit')
        visible = unstaged.get(name) in ('M', 'A')
        if bool(path.stat().st_mode & 0o100) != (mode == '100755'):
            if not visible or git('config', '--bool', '--default', 'true', 'core.filemode') != 'true':
                raise ValueError('hidden worktree edit')
        if not visible and git('hash-object', '--no-filters', '--', name) != blob:
            raise ValueError('hidden worktree edit')
    return dict(root=str(Path.cwd()), branch=git('branch', '--show-current'),
                commit=git('rev-parse', 'HEAD'), tree=git('rev-parse', 'HEAD^{tree}'),
                git_dir=git('rev-parse', '--absolute-git-dir'), inode=Path.cwd().stat().st_ino,
                edits=edits, changes=changes, executable_edits=executable_edits,
                index=hashlib.sha256(os.fsencode(index)).hexdigest())


REFERENCES = {
    'src/review/SHA256SUMS': 'SHA256SUMS',
    'tools/notices.txt': 'notices.txt',
    'tools/results.txt': 'results.txt',
    'tools/exports.txt': 'exports',
}


def start(run, mode):
    record = dict(version=2, mode=mode, run=str(run), source=source(),
                  references={name: digest(Path(name)) for name in REFERENCES if Path(name).is_file()})
    with (run / 'identity.json').open('x') as stream:
        json.dump(record, stream, indent=2)
    for name in ('tools/results.txt', 'tools/notices.txt'):
        if name in record['references']:
            (run / Path(name).name).write_bytes(Path(name).read_bytes())


def inventory(root, exclude=()):
    files = {}

    def visit(folder):
        for path in folder.iterdir():
            name = path.relative_to(root).as_posix()
            if name in exclude:
                continue
            if path.is_symlink():
                raise ValueError('link in evidence')
            if path.is_dir():
                visit(path)
            elif path.is_file():
                files[name] = dict(bytes=path.stat().st_size, sha256=digest(path))
            else:
                raise ValueError('unexpected file type')

    if root.resolve(strict=True) != root:
        raise ValueError('redirected directory')
    visit(root)
    return files


APPLICATIONS = {
    'Sketchboard/build/sketchboard': 'sketchboard.lpi',
    'Templot5/TEMPLOT5_OUTPUT/templot_5.exe': 'OpenTemplot2026_564.lpi',
}

BUILD_INPUTS = ('sbmodel.pas', 'sbassets.pas', 'sbpaint.pas', 'sbcanvas.pas', 'sbwindow.pas',
                'sketchboard.lpr', 'host/open_sketchboard.inc')


def application_files(ide, run, record):
    inputs = {name: record['outputs'][name]['sha256'] for name in BUILD_INPUTS}
    return check_applications(ide, run, record['source'], inputs, complete=record['result'] == 'PASS all')


def regular_file(path):
    if path.resolve(strict=True) != path or not path.is_file():
        raise ValueError(f'redirected or invalid file: {path}')
    return path


def unique_fields(pairs):
    fields = dict(pairs)
    if len(fields) != len(pairs):
        raise ValueError('duplicate build evidence field')
    return fields


def check_selection(selection, source):
    expected = [source[key] for key in ('root', 'branch', 'git_dir', 'inode')]
    if selection != expected or type(selection[-1]) is not int:
        raise ValueError('inconsistent build selection')


def check_applications(ide, receipts, source, inputs, *, complete=True):
    files = {}
    for name, project in APPLICATIONS.items():
        receipt_path = receipts / (project + '.json')
        if not complete and not receipt_path.exists():
            continue
        path = regular_file(ide / name)
        receipt = json.loads(regular_file(receipt_path).read_text(), object_pairs_hook=unique_fields)
        check_selection(receipt['selection'], source)
        if not path.stat().st_size:
            raise ValueError('empty executable for ' + project)
        actual = digest(path)
        if (receipt['project'] != project or receipt['commit'] != source['commit']
                or receipt['inputs'] != inputs or receipt['executable'] != actual):
            raise ValueError('build and receipt disagree for ' + project)
        files[name] = dict(bytes=path.stat().st_size, sha256=actual)
    return files


def finish(run, result, code):
    path = run / 'record.json'
    record = json.loads((run / 'identity.json').read_text(), object_pairs_hook=unique_fields)
    if str(run) != record['run'] or path.exists() or path.is_symlink():
        raise ValueError('already recorded or moved run')
    if result.startswith('PASS ') and source() != record['source']:
        raise ValueError('source changed during verification')
    scratch = run / 'scratch'
    versions = run / 'toolchain'
    record.update(result=result, exit=int(code), run=str(run),
                  scratch=scratch.read_text().removesuffix('\n') if scratch.exists() else None,
                  toolchain=versions.read_text() if versions.exists() else '')
    record['outputs'] = inventory(Path(record['scratch'])) if record['scratch'] else {}
    if result == 'PASS all' or (run / 'ide').is_file():
        record['ide'] = (run / 'ide').read_text().removesuffix('\n')
        record['applications'] = application_files(Path(record['ide']), run, record)
    reports = inventory(run, {'record.json'})
    # The shell appends this last line only if recording succeeds.
    status = (run / 'status').read_bytes() + (result + '\n').encode()
    reports['status'] = dict(bytes=len(status), sha256=hashlib.sha256(status).hexdigest())
    record['reports'] = reports
    if result.startswith('PASS '):
        check_run(run, record, status, capturing=True)
    with path.open('x') as stream:
        json.dump(record, stream, indent=2, sort_keys=True)
        stream.write('\n')
    print('Record SHA-256:', digest(path))


def check_source(run, record):
    # Compare with Git's original log, never with the machine's current checkout.
    with (run / 'log').open('rb') as log:
        log.readline()  # date
        root = os.fsdecode(log.readline().removesuffix(b'\n'))
        commit, tree, *_ = log.readline().split()
    initial = json.loads((run / 'identity.json').read_text(), object_pairs_hook=unique_fields)
    for key in ('run', 'mode', 'version', 'source', 'references'):
        if initial[key] != record[key]:
            raise ValueError('conflicting run identity')
    source = record['source']
    if (root, commit.decode(), tree.decode()) != (source['root'], source['commit'], source['tree']):
        raise ValueError('contradictory source identity')
    if Path(record['scratch']).parent != Path(root) / 'build':
        raise ValueError('scratch location does not match the recorded checkout')


def check_references(run, record):
    if record['references'] != {name: digest(run / path) for name, path in REFERENCES.items()}:
        raise ValueError('inconsistent references')
    for report, count, listing, prefix in [('notices.txt', 10, 'notices', None),
                                           ('SHA256SUMS', 23, 'inputs', ''),
                                           ('exports', 3, None, 'build/')]:
        names = []
        for line in (run / report).read_text().splitlines():
            expected, _, name = line.partition('  ')
            if not name or len(expected) != 64:
                raise ValueError('invalid reference entry')
            names.append(name)
            if prefix is not None and record['outputs'][prefix + name]['sha256'] != expected:
                raise ValueError('retained file differs from ' + report)
        if len(names) != count or len(set(names)) != count:
            raise ValueError('incomplete reference list')
        if listing and sorted(names) != (run / listing).read_text().splitlines():
            raise ValueError('incorrect ' + listing)


def check_safeguards(run):
    safeguards = {
        'guidance': 'PASS AGENTS.md and five Navvie skills',
        'worktree': 'PASS explicit selection, dirty task, clean main, both targets, patch drift and removal',
        'publication': 'PASS local push, tags, deletion, policy, restricted content, history and untouched receiver',
    }
    for name, result in safeguards.items():
        if (run / name).read_bytes() != (result + '\n').encode():
            raise ValueError('incorrect safeguard result ' + name)


def check_results(run, mode):
    check_safeguards(run)
    expected = (run / 'results.txt').read_bytes().splitlines(keepends=True)
    if len(expected) != 16:
        raise ValueError('incomplete reviewed results')
    for name, rows in [('results', expected[:9] if mode == 'public' else expected),
                       ('no-host', expected[-5:]), ('editor', expected[:9]),
                       ('callbacks', expected[-5:]), ('host', expected[9:])]:
        if name == 'host' and mode == 'public':
            continue
        lines = (run / name).read_bytes().splitlines(keepends=True)
        if name not in ('results', 'no-host'):
            lines = [line for line in lines if line.startswith(b'PASS')]
        if lines != rows:
            raise ValueError('inconsistent results in ' + name)


def check_pdf(run):
    def report_lines(name):
        path = run / name
        if not path.is_file():
            raise ValueError('missing report ' + name)
        report = path.read_bytes().decode()
        if not report:
            raise ValueError('empty report ' + name)
        lines = report.splitlines()
        # Require plain LF-delimited text so grep, awk and Python see the same records.
        if '\0' in report or lines != report.removesuffix('\n').split('\n'):
            raise ValueError(f'invalid {name} record separator')
        return lines

    for name, size in (('landscape', '842 x 595'), ('portrait', '595 x 842')):
        lines = report_lines(name)
        for key, value in [('Pages', '1'), ('Page rot', '0'), ('Page size', size + r' pts( +\(A4\))? *')]:
            fields = [line for line in lines if line.partition(':')[0].strip() == key]
            if len(fields) != 1 or not re.fullmatch(key + ': +' + value, fields[0]):
                raise ValueError(f'inconsistent {name} {key}')

    counts = {'image': 0, 'smask': 0}
    numbers = set()
    for line in report_lines('images'):
        row = re.split(r'[ \t]+', line.strip(' \t'))
        if not line.strip(' -') or row[:3] == ['page', 'num', 'type']:
            continue
        if len(row) < 3 or not row[0].isdecimal() or row[2] not in counts:
            raise ValueError('unexpected PDF image row')
        if not row[1].isdecimal() or int(row[1]) in numbers:
            raise ValueError('invalid or duplicate PDF image number')
        if row[0] != '1':
            raise ValueError(f'PDF {row[2]} on page {row[0]} at listing number {row[1]}, expected page 1')
        numbers.add(int(row[1]))
        counts[row[2]] += 1
    if counts != {'image': 20, 'smask': 20}:
        raise ValueError('inconsistent PDF image counts')

    for sample in ('colour', 'colour-right', 'colour-bottom'):
        if (run / (sample + '.ppm')).read_bytes() != b'P6\n1 1\n255\n\xa0\xc0\xe0':
            raise ValueError(f'wrong PDF paper colour in {sample}')


def check_toolchain(run, record, log):
    versions = (run / 'toolchain').read_text()
    if versions != record['toolchain']:
        raise ValueError('incorrect toolchain record')
    tools = ['git version', 'Python', 'Lazarus', 'Free Pascal',
             'pdfinfo version', 'pdfimages version', 'pdftoppm version']
    if record['mode'] == 'all':
        tools.extend(['IDE Lazarus', 'IDE Free Pascal', 'Win64 Lazarus', 'Win64 Free Pascal'])
    compilers = {}
    for tool in tools:
        prefix = tool + ' '
        rows = [line for line in versions.splitlines() if line.startswith(prefix)]
        if len(rows) != 1 or not re.fullmatch(r'\d+(?:\.\d+)+\S*', rows[0][len(prefix):]):
            raise ValueError('missing or conflicting version for ' + tool)
        logged = re.findall(rb'(?m)^' + prefix.encode() + rb'\d.*$', log)
        if logged != [rows[0].encode()]:
            raise ValueError('different version logged for ' + tool)
        if tool.endswith('Free Pascal'):
            compilers[tool] = rows[0][len(prefix):].encode().partition(b'+')[0]

    # Debian adds a packaging suffix to compiler banners but not to fpc -iV.
    def check_banners(report, tool):
        for version in re.findall(rb'(?m)^Free Pascal Compiler version (\S+)', report):
            if version.partition(b'+')[0] != compilers[tool]:
                raise ValueError('compiler banner contradicts ' + tool)

    if record['mode'] == 'all':
        log, applications = log.split(b'\nBuilding Sketchboard/sketchboard.lpi\n')
        editor, win64 = applications.split(b'\nBuilding Templot5/OpenTemplot2026_564.lpi\n')
        check_banners(editor, 'IDE Free Pascal')
        check_banners(win64, 'Win64 Free Pascal')
    check_banners(log, 'Free Pascal')
    check_banners((run / 'callbacks').read_bytes(), 'Free Pascal')
    if record['mode'] != 'public':
        check_banners((run / 'host').read_bytes(), 'Free Pascal')


def check_archive(run, log):
    # The approved 564g digest in src/host/check.sh. Recovery never opens the original ZIP.
    approved = b'751a1a07c408375765e84aa99dcbd7967df76559feb07ebad000fc6ca0c1d585'
    host = (run / 'host').read_bytes()
    checksum = re.compile(rb'(?m)^([0-9a-fA-F]{64})  (/.+)$')
    archives = checksum.findall(log)
    if len(archives) != 1 or archives[0][0] != approved or checksum.search(host):
        raise ValueError('missing or conflicting 564g archive identity')
    expected = [archives[0][1] + b': OK']
    for report in (log, host):
        if re.findall(rb'(?m)^/.+: (?:OK|FAILED.*)$', report) != expected:
            raise ValueError('564g archive check does not match recorded identity')


def target_summary(builds, commit, runtime):
    return [*(f"Compiled {name} {builds[name]['sha256']}" for name in APPLICATIONS),
            'Wine runtime ' + runtime, 'PASS targets ' + commit]


def run_plan(mode):
    if mode not in ('public', 'host', 'all'):
        raise ValueError('unknown verification mode')
    stages = ['notices', 'manifest', 'safeguards', 'staging', 'editor', 'callbacks']
    if mode != 'public':
        stages.append('564g')
    stages.append('exports')
    if mode == 'all':
        stages.extend(('applications', 'Win64'))
    skipped = []
    if mode == 'public':
        skipped.append('NOT RUN host archive and patch')
    if mode != 'all':
        skipped.append('NOT RUN private publication preflight and local application builds')
    skipped.append('NOT RUN real Templot 5 and interactive IDE checks')
    return stages, skipped


def interrupted_stages(run, record, stages, skipped):
    # tools/check advances only after the previous stage succeeded.
    check_inventory('report', record['reports'], inventory(run, {'record.json'}))
    result, stopped = record['result'].split()
    order = ['prerequisites', *stages]
    end = order.index(stopped)
    started = ['Running ' + stage for stage in order[1:end + 1]]
    if (not record['exit'] or (result == 'BLOCKED') != (end == 0)
            or (run / 'status').read_text().splitlines() != [*skipped, *started, record['result']]):
        raise ValueError('contradictory interrupted run')
    outcomes = dict.fromkeys(order, 'NOT RUN')
    outcomes.update(dict.fromkeys(order[:end], 'PASS'))
    outcomes[stopped] = result
    if outcomes['safeguards'] == 'PASS':
        check_safeguards(run)
    return outcomes


def check_run(run, record, status, *, capturing=False):
    mode = record['mode']
    if record['version'] != 2 or 'executable_edits' not in record['source']:
        raise ValueError('missing source checks for hidden edits')
    if (mode not in ('public', 'host', 'all') or
            record['exit'] != 0 or record['result'] != 'PASS ' + mode):
        raise ValueError('expected a completed passing run')
    stages, skipped = run_plan(mode)
    if status.decode().splitlines() != [
            *skipped, *('Running ' + stage for stage in stages), record['result']]:
        raise ValueError('incomplete or contradictory status')
    check_pdf(run)
    for name in ('log', 'inputs', 'listed', 'notices', 'landscape', 'portrait', 'images', 'exports',
                 'colour.ppm', 'colour-right.ppm', 'colour-bottom.ppm'):
        if not record['reports'][name]['bytes']:
            raise ValueError('empty report ' + name)
    for name in ('build/sketchboard', 'build/paint/willowbrook.pdf', 'build/portrait.pdf', 'build/colour.pdf'):
        if not record['outputs'][name]['bytes']:
            raise ValueError('empty output ' + name)
    log = (run / 'log').read_bytes()
    check_toolchain(run, record, log)
    check_references(run, record)
    if not record['outputs'] or record['scratch'] != (run / 'scratch').read_text().removesuffix('\n'):
        raise ValueError('inconsistent scratch record')
    check_source(run, record)
    check_results(run, mode)
    if mode != 'public':
        check_archive(run, log)
    if mode == 'all':
        # Older version 2 archives predate the live target summary.
        lines = [row.decode() for row in log.splitlines()
                 if row.startswith((b'Compiled ', b'Wine runtime ', b'PASS targets '))]
        if capturing or lines:
            runtime = lines[2].removeprefix('Wine runtime ') if len(lines) == 4 else ''
            if (not re.fullmatch(r'absent|[a-f0-9]{64}', runtime)
                    or lines != target_summary(record['applications'], record['source']['commit'], runtime)):
                raise ValueError('inconsistent live target summary')
        target = 'build/win64/sketchboard.exe'
        host = 'Templot5/TEMPLOT5_OUTPUT/templot_5.exe'
        expected = (f"{record['outputs'][target]['sha256']}  {Path(record['scratch']) / target}\n"
                    f"{record['applications'][host]['sha256']}  {Path(record['ide']) / host}\n")
        if not record['outputs'][target]['bytes'] or (run / 'win64').read_text() != expected:
            raise ValueError('inconsistent Win64 outputs')


def check_inventory(kind, expected, actual):
    if not isinstance(expected, dict):
        raise ValueError(f'invalid {kind} inventory')
    for name in sorted(actual.keys() | expected.keys()):
        if name not in actual or actual[name] != expected.get(name):
            raise ValueError(f'{kind} inventory mismatch: {name}')


def pinned_json(path, pin):
    raw = path.read_bytes()
    if path.is_symlink() or hashlib.sha256(raw).hexdigest() != pin:
        raise ValueError('record digest mismatch')
    return json.loads(raw, object_pairs_hook=unique_fields)


def verify(run, pin, mappings):
    record = pinned_json(run / 'record.json', pin)
    try:
        verify_files(run, record, mappings)
    except (ValueError, KeyError, OSError, TypeError) as exc:
        raise ValueError(f"recorded revision {record['source']['commit']}: {exc}") from exc
    print('Verified', record['result'], record['source']['commit'])


def verify_files(run, record, mappings):
    check_inventory('report', record['reports'], inventory(run, {'record.json'}))
    check_run(run, record, (run / 'status').read_bytes())
    locations = {Path(record['scratch'])}
    if record['mode'] == 'all':
        ide = Path(record['ide'])
        if str(ide) + '\n' != (run / 'ide').read_text():
            raise ValueError('IDE location mismatch')
        locations.add(ide)
    moved = {}
    for old, new in mappings or []:
        if old in moved or old not in locations or not new.is_absolute():
            raise ValueError('unexpected relocation')
        moved[old] = new
    scratch = Path(record['scratch'])
    check_inventory('output', record['outputs'], inventory(moved.get(scratch, scratch)))
    if record['mode'] == 'all' and application_files(moved.get(ide, ide), run, record) != record['applications']:
        raise ValueError('application inventory mismatch')


def check_configurations(ide):
    prefix = f'$PROJECT_DIR$/{ide.name}/'
    for output, project in APPLICATIONS.items():
        folder = Path(output).parts[0]
        title, launch = ('Templot 5', 'tools/templot') if folder == 'Templot5' else ('Sketchboard', output)
        path = ide.parent / '.idea/runConfigurations' / (folder + '.xml')
        regular_file(ide / folder / project)
        if not os.access(regular_file(ide / launch), os.X_OK):
            raise ValueError('cannot launch ' + title)
        component = ElementTree.parse(regular_file(path)).getroot()
        config, = component
        expected = dict(backend='LAZBUILD', entryFile=prefix + folder + '/' + project,
                        executable=prefix + launch, workingDirectory=prefix + folder)
        method, = config.findall('method')
        options = [(item.get('name'), item.get('value')) for item in config.findall('option')]
        if (component.tag != 'component' or component.get('name') != 'ProjectRunConfigurationManager'
                or config.tag != 'configuration' or config.get('name') != title
                or config.get('type') != 'FreePascalProgramConfiguration'
                or config.get('factoryName') != 'Program' or config.get('default') != 'false'
                or len(config) != len(expected) + 1 or method.attrib != {'v': '2'} or len(method)
                or len(options) != len(expected) or dict(options) != expected):
            raise ValueError('unexpected PyCharm configuration for ' + title)


def selected_ide():
    ide = Path(subprocess.check_output(['git', 'config', '--local', '--get', 'navvie.ide'],
                                       text=True).removesuffix('\n'))
    selector = ide / 'tools/worktree'
    if digest(regular_file(selector)) != digest(Path(__file__).with_name('worktree')):
        raise ValueError('unexpected installed selector')
    status = subprocess.run([selector, 'status'], capture_output=True, text=True)
    if status.returncode or status.stderr:
        raise ValueError(status.stderr.strip() or 'selector status failed')
    if (ide / 'active').readlink() != Path.cwd():
        raise ValueError('selected checkout differs from current checkout')
    return ide


def check_targets():
    ide = selected_ide()
    check_configurations(ide)
    current = source()
    check_selection(json.loads(regular_file(ide / 'tools/selected.json').read_bytes()), current)
    inputs = {name: digest(Path('src') / name) for name in BUILD_INPUTS}
    builds = check_applications(ide, ide / 'tools', current, inputs)
    wine = ide / 'tools/prefix/drive_c/TEMPLOT_DEV/templot_5.exe'
    runtime = digest(regular_file(wine)) if wine.exists() or wine.is_symlink() else 'absent'
    print(*target_summary(builds, current['commit'], runtime), sep='\n')


def valid_hash(value, size):
    return isinstance(value, str) and len(value) == size and value != '0' * size and re.fullmatch('[0-9a-f]+', value)


def hosted_jobs(rows):
    if not isinstance(rows, list) or not rows:
        raise ValueError('missing hosted jobs')
    by_run = {}
    ids = set()
    for row in rows:
        if (not isinstance(row, dict) or set(row) != {
                'run', 'job', 'attempt', 'event', 'head', 'tested', 'tree', 'toolchain', 'result'}
                or any(type(row[k]) is not int or row[k] <= 0 for k in ('run', 'job', 'attempt'))
                or not all(valid_hash(row[k], 40) for k in ('head', 'tested', 'tree'))
                or not valid_hash(row['toolchain'], 64)
                or row['event'] not in ('pull_request', 'push')
                or row['result'] not in ('PASS', 'FAIL', 'BLOCKED', 'NOT RUN')):
            raise ValueError('invalid hosted job')
        if row['job'] in ids or row['run'] in by_run:
            raise ValueError('duplicate job or run')
        ids.add(row['job'])
        by_run[row['run']] = row
    return by_run


def resume(args):
    if len(args.local) > 1 or len(args.hosted) > 1:
        raise ValueError('supply each evidence source only once')
    if args.map and not args.local:
        raise ValueError('relocation requires a local record')
    if not args.local and not args.hosted:
        raise ValueError('supply local or hosted evidence')
    current = json.load(sys.stdin, object_pairs_hook=unique_fields)
    fields = {'origin', 'commit', 'approvals', 'dependencies', 'reviews', 'required', 'pycharm'}
    if args.hosted:
        fields.update(('target', 'jobs'))
    if args.local:
        fields.add('toolchain')
    if not isinstance(current, dict) or not current.keys() <= fields:
        raise ValueError('unexpected resumption fields')
    os.environ['GIT_NO_REPLACE_OBJECTS'] = '1'
    checkout = source()
    origin = subprocess.check_output(['git', 'remote', 'get-url', '--all', 'origin'], text=True).splitlines()
    if origin != [current['origin']] or current['commit'] != checkout['commit']:
        raise ValueError('repository or current commit mismatch')
    context = {key: current[key] for key in ('approvals', 'dependencies', 'required', 'reviews')}
    if not all(isinstance(value, str) and value.strip() for value in context.values()):
        raise ValueError('incomplete resumption context')
    if type(current['pycharm']) is not bool:
        raise ValueError('specify whether PyCharm applies')
    if current['pycharm']:
        selected_ide()
    context.update(source=checkout, pycharm=checkout['root'] if current['pycharm'] else None)
    summary = dict(current=context, evidence={})
    if args.local:
        path, pin = args.local[0]
        run = Path(path).absolute()
        summary['local'] = resume_local(run, pin, args.map, current, checkout)
        summary['evidence']['local'] = str(run)
    if args.hosted:
        path, pin = args.hosted[0]
        summary['hosted'] = resume_hosted(Path(path), pin, current, checkout)
        summary['evidence']['hosted'] = str(Path(path).absolute())
    print(json.dumps(summary))
    if ((args.local and not summary['local']['reuse'])
            or (args.hosted and not all(row['reuse'] for row in summary['hosted']))):
        sys.exit(1)


def resume_local(run, pin, mappings, current, checkout):
    record = pinned_json(run / 'record.json', pin)
    stages, skipped = run_plan(record['mode'])
    toolchain = digest(run / 'toolchain') if record['toolchain'] else None
    if record['result'].startswith(('FAIL ', 'BLOCKED ')):
        outcomes = interrupted_stages(run, record, stages, skipped)
        matches = False
    else:
        verify_files(run, record, mappings)
        outcomes = dict.fromkeys(['prerequisites', *stages], 'PASS')
        matches = (record['source'] == checkout and current['toolchain'] == toolchain
                   and record['references'] == {key: digest(Path(key)) for key in REFERENCES})
    return dict(source=record['source'], references=record['references'], toolchain=toolchain,
                result=record['result'], stages=outcomes, skipped=skipped, reuse=matches)


def resume_hosted(path, pin, current, checkout):
    saved = pinned_json(path, pin)
    recent = hosted_jobs(current['jobs'])
    target = current['target']
    if not isinstance(saved, dict) or set(saved) != {'origin', 'jobs'} or saved['origin'] != current['origin']:
        raise ValueError('hosted repository mismatch')
    if not isinstance(target, dict) or set(target) != {'event', 'tested', 'tree'}:
        raise ValueError('invalid hosted target')
    if target['event'] == 'push':
        main = subprocess.check_output(['git', 'rev-parse', 'refs/remotes/origin/main'], text=True).strip()
        tested = target['tested'] == main == checkout['commit'] and target['tree'] == checkout['tree']
    else:
        tested = target['event'] == 'pull_request' and target['tested'] != checkout['commit']
    results = []
    for job in hosted_jobs(saved['jobs']).values():
        identity = {key: job[key] for key in ('event', 'tested', 'tree')}
        observed = recent.pop(job['run'], None)
        matches = (tested and target == identity and job['head'] == checkout['commit']
                   and not checkout['edits'] and observed == job)
        row = dict(job, matches=matches, reuse=matches and job['result'] == 'PASS')
        if observed != job:
            row['current'] = observed
        results.append(row)
    results.extend(dict(job, matches=False, reuse=False, new=True) for job in recent.values())
    return results


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest='action', required=True)
    commands.add_parser('targets', help='verify the selected checkout and both PyCharm builds')
    recovery = commands.add_parser('resume', help='compare private evidence with refreshed observations on stdin')
    recovery.add_argument('--hosted', nargs=2, action='append', default=[], metavar=('JOBS', 'SHA256'))
    recovery.add_argument('--local', nargs=2, action='append', default=[], metavar=('RUN', 'SHA256'))
    check = commands.add_parser('verify', help='compare a private run with its original SHA-256')
    check.add_argument('directory', type=Path)
    check.add_argument('sha256')
    for command in (check, recovery):
        command.add_argument('--map', type=Path, nargs=2, action='append', metavar=('ORIGINAL', 'PRESERVED'))
    commands.add_parser('pdf', help='internal to tools/check').add_argument('directory', type=Path)
    for name in ('start', 'finish'):
        capture = commands.add_parser(name, help='internal to tools/check')
        capture.add_argument('directory', type=Path)
        capture.add_argument('values', nargs=1 if name == 'start' else 2)
    args = parser.parse_args()
    if args.action == 'resume':
        resume(args)
    elif args.action == 'targets':
        check_targets()
    elif args.action == 'pdf':
        check_pdf(args.directory)
    elif args.action == 'verify':
        verify(args.directory.absolute(), args.sha256, args.map)
    else:
        {'start': start, 'finish': finish}[args.action](args.directory, *args.values)


if __name__ == '__main__':
    try:
        main()
    except (OSError, ValueError, TypeError, KeyError, RuntimeError, ElementTree.ParseError,
            subprocess.CalledProcessError) as exc:
        sys.exit(f'Evidence unavailable: {exc}')

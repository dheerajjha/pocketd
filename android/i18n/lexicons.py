#!/usr/bin/env python3
"""Refresh the on-device Ask dictionaries and portable test vectors from PocketdKit."""
import json
import re
from pathlib import Path
from textwrap import dedent

android = Path(__file__).resolve().parents[1]
kit = android.parent / 'Sources/PocketdKit'
tests = android.parent / 'Tests/PocketdKitTests'
words = android / 'app/src/main/resources/ask'
vectors = android / 'app/src/test/resources/ask'
for directory in (words, vectors):
    directory.mkdir(exist_ok=True, parents=True)

languages = {}
for table in (kit / 'Language').glob('AskLexicon+*.swift'):
    for code, block in re.findall(r'"([a-zA-Z-]+)": """\n(.*?)\n\s*"""', table.read_text(), re.S):
        languages[code] = dedent(block).strip() + '\n'
assert len(languages) == 33
# The Android resource lookup can choose a different translation when both iPhone catalogues contain a
# question. Also accept these idioms as direct list questions when a person types them instead of tapping.
additions = {
    'ar': 'move=!ما مدى نشاطي',
    'el': 'move=!πόση δραστηριότητα είχα',
    'es': 'move=!cuánta actividad he tenido',
    'fr': 'move=!quelle a été mon activité',
    'he': 'move=!מה הייתה רמת הפעילות שלי',
    'hr': 'sleep=!kakvo je bilo moje spavanje; move=!kakva je danas bila moja aktivnost',
    'id': 'late=lewat tenggat; fill=ada yang',
    'ko': 'late=기한이 지난 항목이; rem=마감인 항목은; fill=뭐예요|있어요',
    'pl': 'move=!jaka była moja dzisiejsza aktywność',
    'ru': 'sleep=!каким был мой сон',
    'th': 'move=เคลื่อนไหวร่างกายมากแค่ไหน',
}
for code, text in languages.items():
    (words / (code + '.txt')).write_text(text + (additions[code] + '\n' if code in additions else ''))

def fixtures(name, lines):
    (vectors / (name + '.txt')).write_text(''.join('\t'.join(row).replace('\n', r'\n') + '\n' for row in lines))

def strings(s):
    return [json.loads(x) for x in re.findall(r'"(?:[^"\\]|\\.)*"', s)]

changes = (tests / 'AskLanguageChangeTests.swift').read_text()
questions = (tests / 'AskLanguageTests.swift').read_text()
rows = [strings(x) for x in questions.splitlines() if '.init(code: "' in x]
assert sorted(x[0] for x in rows) == sorted(languages)
fixtures('questions', rows)
sample = (android.parent / 'App/Sources/Diagnostics/SampleDay.swift').read_text()
days = re.findall(r'"([a-zA-Z-]+)": "([^"\n]+\|[^"\n]+)"', sample)
assert len(days) == 34 and all(len(day.split('|')) == 9 for _, day in days)
examples = android / 'app/src/debug/resources/sample-days.txt'
examples.parent.mkdir(parents=True, exist_ok=True)
examples.write_text(''.join(code + '|' + day + '\n' for code, day in days))
rows = []
for line in changes.splitlines():
    if '.init("' in line:
        row = strings(line)
        if len(row) == 3:
            row.append('-' if 'nil)' in line else 'tomorrow at 9:00')
        rows.append(row)
fixtures('reminders', rows)
for name, source in [('unread', changes), ('recall', changes), ('claims', changes), ('ordinary', changes), ('anythingElse', questions)]:
    block = source.split('func ' + name + '(')[0].rsplit('arguments: [', 1)[-1]
    fixtures(name, (strings(m) for m in re.findall(r'\("[\w-]+", "[^"\n]+"\)', block)))

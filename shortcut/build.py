# Builds the "Open in Photos" shortcut. Input from YearsAgo:
# "2025-12-28|3|5" = the 3rd of the 5 photos and videos taken that day,
# oldest first. (Find Photos compares dates by day, not by time.)
#   --debug   shows what it found before opening
#   --mac     outputs the found photo's date instead of opening it (to test on a Mac)
import plistlib, sys, uuid
debug, mac = '--debug' in sys.argv, '--mac' in sys.argv
U = lambda: str(uuid.uuid4()).upper()
def tok(name, uid): return {'OutputName': name, 'OutputUUID': uid, 'Type': 'ActionOutput'}
def att(t): return {'Value': t, 'WFSerializationType': 'WFTextTokenAttachment'}
def tstr(*parts):
    text, ranges = '', {}
    for p in parts:
        if isinstance(p, str): text += p
        else: ranges['{%d, 1}' % (len(text.encode('utf-16-le')) // 2)] = p; text += '\ufffc'
    return {'Value': {'attachmentsByRange': ranges, 'string': text}, 'WFSerializationType': 'WFTextTokenString'}
def act(i, **p): return {'WFWorkflowActionIdentifier': 'is.workflow.actions.' + i, 'WFWorkflowActionParameters': p}
inp = {'Type': 'ExtensionInput'}
s, day, index, total, d, e, f, pick, c, det = (U() for _ in range(10))
actions = [
    act('text.split', UUID=s, text=att(inp), WFTextSeparator='Custom', WFTextCustomSeparator='|'),
    act('getitemfromlist', UUID=day, WFInput=att(tok('Split Text', s)), WFItemSpecifier='First Item'),
    act('getitemfromlist', UUID=index, WFInput=att(tok('Split Text', s)), WFItemSpecifier='Item At Index', WFItemIndex='2'),
    act('getitemfromlist', UUID=total, WFInput=att(tok('Split Text', s)), WFItemSpecifier='Item At Index', WFItemIndex='3'),
    # The "Date" action gives one date ("Get Dates from Input" gives a list).
    act('date', UUID=d, WFDateActionMode='Specified Date', WFDateActionDate=tstr(tok('Item from List', day))),
    act('adjustdate', UUID=e, WFAdjustOperation='Add', WFDate=tstr(tok('Date', d)),
        WFDuration={'Value': {'Magnitude': '1', 'Unit': 'days'}, 'WFSerializationType': 'WFQuantityFieldValue'}),
    act('filter.photos', UUID=f,
        WFContentItemFilter={'Value': {'WFActionParameterFilterPrefix': 1, 'WFContentPredicateBoundedDate': False,
            'WFActionParameterFilterTemplates': [{'Operator': 1003, 'Property': 'Date Taken', 'Removable': True,
                'Values': {'Date': att(tok('Date', d)), 'AnotherDate': att(tok('Adjusted Date', e))}}]},
            'WFSerializationType': 'WFContentPredicateTableTemplate'},
        WFContentItemSortProperty='Date Taken', WFContentItemSortOrder='Oldest First', WFContentItemLimitEnabled=False),
    act('getitemfromlist', UUID=pick, WFInput=att(tok('Photos', f)), WFItemSpecifier='Item At Index',
        WFItemIndex=att(tok('Item from List', index))),
]
if debug or mac:
    actions.append(act('count', UUID=c, Input=att(tok('Photos', f))))
    actions.append(act('properties.images', UUID=det, WFInput=att(tok('Item from List', pick)), WFContentItemPropertyName='Date Taken'))
    report = tstr('Input: ', inp, '\nPhotos that day: ', tok('Count', c), ' (YearsAgo counted ', tok('Item from List', total),
                  ')\nOpening number ', tok('Item from List', index), ', taken ', tok('Details of Images', det))
    actions.append(act('output', WFNoOutputSurfaceBehavior='Do Nothing', WFOutput=report) if mac else act('showresult', Text=report))
if not mac:
    actions.append({'WFWorkflowActionIdentifier': 'com.apple.mobileslideshow.OpenAssetIntent', 'WFWorkflowActionParameters': {'UUID': U(),
        'AppIntentDescriptor': {'AppIntentIdentifier': 'OpenAssetIntent', 'BundleIdentifier': 'com.apple.mobileslideshow',
                                'Name': 'Photos', 'TeamIdentifier': '0000000000'},
        'target': att(tok('Item from List', pick))}})
wf = {'WFWorkflowActions': actions, 'WFWorkflowClientVersion': '3218.0.4', 'WFWorkflowMinimumClientVersion': 900,
      'WFWorkflowMinimumClientVersionString': '900',
      'WFWorkflowIcon': {'WFWorkflowIconStartColor': 4282601983, 'WFWorkflowIconGlyphNumber': 61440},
      'WFWorkflowImportQuestions': [], 'WFWorkflowTypes': [], 'WFWorkflowHasShortcutInputVariables': True,
      'WFWorkflowInputContentItemClasses': ['WFStringContentItem'],
      'WFWorkflowOutputContentItemClasses': ['WFStringContentItem'] if mac else [], 'WFQuickActionSurfaces': []}
out = sys.argv[sys.argv.index('-o') + 1] if '-o' in sys.argv else 'Open in Photos.unsigned.shortcut'
plistlib.dump(wf, open(out, 'wb'), fmt=plistlib.FMT_BINARY)

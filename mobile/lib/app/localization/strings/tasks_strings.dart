/// Tasks, notifications and profile/settings strings.
///
/// English entries for shared keys already live in the common catalog in
/// `app_localizations.dart`; this catalog adds Telugu and Hindi for those
/// keys and defines the task/notification/profile-specific keys in all
/// three languages.
const Map<String, Map<String, String>> tasksStrings = {
  'en': {
    // Dashboard / progress
    'reminderTime': 'Reminder time',
    'primaryBadge': 'Primary',
    'activitiesDone': '{completed} of {total} activities done',
    'countToday': '{count} today',
    'countOverdue': '{count} overdue',
    'countSkipped': '{count} skipped',
    'progressSemantics':
        '{percentage} percent complete, {completed} of {total} activities completed, {overdue} overdue',
    'reasonValue': 'reason {value}',
    'acres': 'Acres',
    'minutesShort': 'min',

    // Farm timeline
    'timezoneUnresolvedToday':
        'Farm timezone is not resolved. Today cannot be determined.',
    'dayActivities': '{count} activities',
    'dayCompleted': '{count} completed',
    'noActivitiesInDay': 'no activities',

    // Activity details / history
    'unableUpdateActivity': 'Unable to update this activity.',
    'whyReopen': 'Why was this completed by mistake?',
    'correctionHint': 'Short explanation (saved in the activity history)',
    'recordedDateChange': 'recorded date {previous} → {new}',
    'reasonLabel': 'reason: {value}',
    'byValue': 'by {value}',
    'eventRescheduled': 'Rescheduled',
    'eventRestored': 'Restored',
    'eventReopened': 'Reopened',
    'eventCorrected': 'Corrected',
    'eventUpdated': 'Updated',
    'activityUnavailable': 'This activity is no longer available.',
    'activityUnavailableHint':
        'It may have been deleted, or it belongs to another account.',
    'goHome': 'Go home',
    'lastSyncedTime': 'Last synced {time}',
    'noSavedData': 'No saved data available',
    'unableRefresh': 'Unable to refresh',

    // Schedule review
    'unableLoadSchedule': 'Unable to load this crop schedule.',
    'aiUnavailableManual':
        'AI rescheduling is unavailable. You can still reschedule manually.',
    'unchanged': '(unchanged)',

    // Conflict review
    'notFound': 'Not found',
    'activityGoneServer':
        'This activity is no longer on the server. Keep the server state or cancel the offline change.',
    'conflictOfflineUnavailable':
        'You are offline and no saved server copy is available. You can still resolve this later.',
    'conflictOfflineReapply':
        'Connect to the internet to reapply your change or choose a new date.',
    'conflictRecheckNote':
        'The server is checked again before your choice is saved.',
    'conflictResolutionFailed':
        'Could not resolve this change. Review the latest server state and try again.',
    'conflictExplainRevision':
        'This activity changed on another device. Compare both versions before choosing.',
    'conflictExplainDeleted':
        'This activity was deleted on the server. Keep the server state or review the change later.',
    'conflictExplainCropClosed':
        'This crop was harvested or cancelled, so its plan can no longer be changed.',
    'conflictExplainPermission':
        'You no longer have permission to change this activity.',
    'conflictExplainValidation':
        'The server no longer accepts this change as entered.',
    'conflictExplainAuthentication':
        'Your session expired. Sign in again before applying this change.',
    'conflictExplainConnectivity':
        'You are offline. You can review now and apply the change when connected.',
    'conflictExplainUnknown':
        'This saved change could not be matched with the server. Review both versions before choosing.',

    // Farm history
    'historyInfo':
        'Harvested and cancelled crops are kept for your records. They do not count towards current farm progress and no longer create reminders.',
    'noCropHistory': 'No crop history yet',
    'noCropHistoryHint':
        'A crop appears here after it is harvested or cancelled.',
    'harvested': 'Harvested',
    'cancelled': 'Cancelled',
    'historySummary':
        '{completed} completed · {skipped} skipped · {total} activities',

    // Notification preferences extras
    'quietHoursStart': 'Quiet hours · start',
    'quietHoursEnd': 'Quiet hours · end',
    'done': 'Done',

    // Profile / settings
    'farmer': 'Farmer',
    'mobileNumber': 'Mobile number',
    'profile': 'Profile',
    'account': 'Account',
    'personalInformation': 'Personal information',
    'personalInformationHint': 'Name, language and experience',
    'accountSecurity': 'Account security',
    'accountSecurityHint': 'Password and sign-in',
    'support': 'Support',
    'helpSupport': 'Help and support',
    'helpSupportHint': 'Guides and contact',
    'aboutApp': 'About FarmMate AI',
    'versionLabel': 'Version {value}',
    'comingLater': '{label} is coming in a later update.',
    'lightHint': 'Always use the light appearance',
    'darkHint': 'Always use the dark appearance',
    'systemHint': 'Follow the device appearance automatically',
    'logoutQuestion': 'Log out?',
    'logoutPending':
        'You have {count} unsynced change(s). They stay saved on this device for this account and will sync when you sign in again.',
    'logoutMessage': 'You will need to sign in again to use FarmMate AI.',
    'cancel': 'Cancel',
    'logout': 'Log out',
    'notificationsRowHint': 'Reminders, weather and daily briefing',

    // Edit profile
    'editProfile': 'Edit Profile',
    'farmingProfile': 'Farming Profile',
    'preferredLanguage': 'Preferred Language',
    'farmingExperience': 'Farming Experience',
    'years': 'years',
    'updateFarmingProfile': 'Update your farming profile',
    'profileUpdated': 'Profile updated successfully.',
    'profileNotFound': 'Farmer profile not found.',
    'name': 'Name',

    // Priority / skip-reason labels (mapped from models at the widget layer)
    'priorityLow': 'Optional',
    'priorityMedium': 'Recommended',
    'priorityHigh': 'Important',
    'priorityCritical': 'Critical',
    'skipReasonRain': 'Rain or weather conditions',
    'skipReasonNotRequired': 'Activity not required',
    'skipReasonResources': 'Resources unavailable',
    'skipReasonLabour': 'Labour unavailable',
    'skipReasonMissedWindow': 'Missed suitable time',
    'skipReasonOther': 'Other reason',
  },
  'te': {
    // Shared task keys translated here
    'reminderTime': 'గుర్తుచేసే సమయం',
    'appName': 'FarmMate AI',
    'selectDate': 'పనులు చూడటానికి తేదీని ఎంచుకోండి.',
    'noActivitiesOn': '{date}న ఏ పనులు లేవు.',
    'farmLocationUnresolved':
        'పొలం స్థానం నిర్ధారించబడలేదు. పొలం స్థానం నవీకరించే వరకు ఈరోజు మరియు గడువు మించిన తేదీలు అందుబాటులో ఉండకపోవచ్చు.',
    'daysOverdue': '{count} రోజులు గడువు మించింది',
    'oneDayOverdue': '1 రోజు గడువు మించింది',
    'actualStart': 'వాస్తవ ప్రారంభం',
    'purpose': 'ఉద్దేశం',
    'instructions': 'సూచనలు మరియు జాగ్రత్తలు',
    'skipRecord': 'దాటవేత రికార్డు',
    'skipReason': 'దాటవేత కారణం',
    'noReasonRecorded': 'కారణం నమోదు చేయలేదు',
    'manageRemainingSubtitle':
        'ఈ పంట షెడ్యూల్ మిగిలిన పనులను ఎలా నిర్వహించాలనుకుంటున్నారు?',
    'rescheduleAi': 'AI ఉపయోగించి తేదీలు మార్చండి',
    'rescheduleAiSubtitle':
        'FarmMate సమీక్ష కోసం కొత్త తేదీలను సూచిస్తుంది. మీరు నిర్ధారించే వరకు ఏమీ మారదు.',
    'rescheduleManual': 'తేదీలను స్వయంగా మార్చండి',
    'rescheduleManualSubtitle':
        'మిగిలిన తేదీలను మీరే సవరించి ఒకేసారి సేవ్ చేయండి.',
    'keepSchedule': 'మిగిలిన షెడ్యూల్ మార్చవద్దు',
    'keepScheduleSubtitle': 'మీరు మార్చిన పని మాత్రమే నవీకరించబడుతుంది.',
    'whenCompleted': 'ఇది ఎప్పుడు పూర్తయింది?',
    'newScheduledDate': 'కొత్త షెడ్యూల్ తేదీ',
    'correctRecordedDate': 'నమోదైన తేదీని సరిచేయండి',
    'whyCorrect': 'ఇది ఎందుకు సరిచేయబడుతోంది?',
    'whySkip': 'దీన్ని ఎందుకు దాటవేస్తున్నారు?',
    'criticalSkipWarning': 'ఇది కీలక పని. దాటవేస్తే పంటపై ప్రభావం పడవచ్చు.',
    'tellUs': 'ఏం జరిగిందో చెప్పండి',
    'skipActivity': 'పనిని దాటవేయండి',
    'todayQuick': 'ఈరోజు',
    'yesterday': 'నిన్న',
    'useDate': '{date} ఉపయోగించండి',
    'aiScheduleReview': 'AI షెడ్యూల్ సమీక్ష',
    'editSchedule': 'షెడ్యూల్ సవరించండి',
    'revision': 'పునర్విమర్శ {value}',
    'noChangesAi': 'AI మార్పులు అవసరమని ఏమీ కనుగొనలేదు.',
    'applyAi': 'AI షెడ్యూల్ వర్తించండి',
    'editDates': 'తేదీలు సవరించండి',
    'preview': 'మునుజూపు',
    'saveChanges': 'మార్పులు సేవ్ చేయండి',
    'noOpenActivities': 'ఈ పంటకు తెరిచిన పనులు మిగలలేదు.',
    'changesValid': 'మార్పులు సరైనవి.',
    'estimatedHarvest': 'అంచనా కోత: {previous} → {proposed} (అంచనా మాత్రమే)',
    'modified': 'మార్చబడింది',
    'was': 'గతం {date}',
    'marking': 'గుర్తిస్తోంది...',
    'noUnread': 'చదవని నోటిఫికేషన్లు లేవు',
    'noNotifications': 'ఇంకా నోటిఫికేషన్లు లేవు',
    'notificationsHint':
        'పని రిమైండర్లు, వాతావరణ హెచ్చరికలు మరియు AI సలహాలు ఇక్కడ కనిపిస్తాయి.',
    'todayUpper': 'ఈరోజు',
    'yesterdayUpper': 'నిన్న',
    'earlier': 'మునుపటి',
    'notificationPreferences': 'నోటిఫికేషన్ సెట్టింగ్‌లు',
    'dailySummaries': 'రోజువారీ సారాంశాలు',
    'morningBriefing': 'ఉదయ సారాంశం',
    'morningBriefingHint': 'రోజు ప్రణాళిక, ప్రతి ఉదయం ఒకసారి.',
    'eveningSummary': 'సాయంత్ర సారాంశం',
    'eveningSummaryHint': 'మిగిలి ఉన్న వాటి సారాంశం (ఐచ్ఛికం).',
    'activityReminders': 'పని రిమైండర్లు',
    'activityRemindersHint': 'పనులకు ముందస్తు మరియు అదే రోజు రిమైండర్లు.',
    'advanceReminder': 'ముందస్తు రిమైండర్',
    'advanceReminderValue': '{count} రోజు(ల) ముందు',
    'defaultReminderTime': 'డిఫాల్ట్ రిమైండర్ సమయం',
    'agriculturalAlerts': 'వ్యవసాయ హెచ్చరికలు',
    'cropStageAlerts': 'పంట దశ హెచ్చరికలు',
    'overdueAlerts': 'గడువు మించిన హెచ్చరికలు',
    'weatherAlerts': 'సంబంధిత వాతావరణ హెచ్చరికలు',
    'aiRecommendations': 'AI సిఫార్సులు',
    'harvestReminders': 'కోత రిమైండర్లు',
    'delivery': 'పంపిణీ',
    'quietHours': 'నిశ్శబ్ద సమయం',
    'quietHoursHint': 'ఈ సమయాల్లో నోటిఫికేషన్లు ఆపండి.',
    'quietHoursRange': '{start} నుండి {end} వరకు',
    'sound': 'శబ్దం',
    'vibration': 'కంపనం',
    'systemPermission': 'సిస్టమ్ అనుమతి',
    'permissionGranted': 'అనుమతించబడింది',
    'permissionDenied': 'అనుమతించబడలేదు',
    'permissionUnknown': 'తెలియదు',
    'permissionHint': 'మీరు దీన్ని ఎప్పుడైనా పరికర సెట్టింగ్‌లలో మార్చవచ్చు.',
    'preferencesSaved': 'నోటిఫికేషన్ సెట్టింగ్‌లు సేవ్ అయ్యాయి.',
    'unableSave': 'సేవ్ చేయలేకపోయాం. మళ్లీ ప్రయత్నించండి.',
    'english': 'English',
    'telugu': 'తెలుగు',
    'hindi': 'हिन्दी',
    'keepMine': 'నా మార్పు ఉంచండి',
    'keepServer': 'సర్వర్ స్థితి ఉంచండి',
    'reviewAnotherDate': 'మరో తేదీ ఎంచుకోండి',
    'resolveLater': 'తర్వాత పరిష్కరించండి',
    'conflictTitle': 'మార్పు ఘర్షణ',
    'conflictSubtitle': 'షెడ్యూల్ మరెక్కడో మారినందున ఈ మార్పు సింక్ కాలేదు.',
    'yourOfflineChange': 'మీ ఆఫ్లైన్ మార్పు',
    'serverState': 'తాజా సర్వర్ స్థితి',
    'cachedState': 'మొదట కాష్ చేసినది',
    'conflictReason': 'కారణం',
    'keepMineInvalid': 'ఈ మార్పు ఇకపై అలాగే వర్తించబడదు.',
    'reviewLifecycleFirst':
        'సర్వర్‌లో పని పూర్తయింది లేదా దాటవేయబడింది. ఎంచుకునే ముందు సమీక్షించండి.',
    'conflictOfflineUnavailable':
        'మీరు ఆఫ్‌లైన్‌లో ఉన్నారు మరియు సేవ్ చేసిన సర్వర్ కాపీ అందుబాటులో లేదు. తర్వాత పరిష్కరించవచ్చు.',
    'conflictOfflineReapply':
        'మీ మార్పును మళ్లీ వర్తించడానికి లేదా కొత్త తేదీ ఎంచుకోవడానికి ఇంటర్నెట్‌కు కనెక్ట్ అవ్వండి.',
    'conflictRecheckNote':
        'మీ ఎంపిక సేవ్ అయ్యే ముందు సర్వర్ మళ్లీ తనిఖీ చేయబడుతుంది.',
    'conflictResolutionFailed':
        'ఈ మార్పును పరిష్కరించలేకపోయాం. తాజా సర్వర్ స్థితిని చూసి మళ్లీ ప్రయత్నించండి.',
    'conflictExplainRevision':
        'ఈ పని మరో పరికరంలో మారింది. ఎంచుకునే ముందు రెండు వెర్షన్లను పోల్చండి.',
    'conflictExplainDeleted':
        'ఈ పని సర్వర్‌లో తొలగించబడింది. సర్వర్ స్థితిని ఉంచండి లేదా తర్వాత సమీక్షించండి.',
    'conflictExplainCropClosed':
        'ఈ పంట కోత లేదా రద్దు అయింది, కాబట్టి దాని ప్రణాళికను ఇక మార్చలేరు.',
    'conflictExplainPermission': 'ఈ పనిని మార్చే అనుమతి ఇప్పుడు మీకు లేదు.',
    'conflictExplainValidation': 'సర్వర్ ఈ మార్పును ఇలాగే ఇకపై అంగీకరించదు.',
    'conflictExplainAuthentication':
        'మీ సెషన్ ముగిసింది. ఈ మార్పును వర్తించే ముందు మళ్లీ సైన్ ఇన్ చేయండి.',
    'conflictExplainConnectivity':
        'మీరు ఆఫ్‌లైన్‌లో ఉన్నారు. ఇప్పుడు సమీక్షించి, కనెక్ట్ అయినప్పుడు మార్పును వర్తించవచ్చు.',
    'conflictExplainUnknown':
        'ఈ సేవ్ చేసిన మార్పును సర్వర్‌తో సరిపోల్చలేకపోయాం. ఎంచుకునే ముందు రెండు వెర్షన్లను సమీక్షించండి.',
    'discard': 'తొలగించండి',

    // Dashboard / progress
    'primaryBadge': 'ప్రధానం',
    'activitiesDone': '{total}లో {completed} పనులు పూర్తయ్యాయి',
    'countToday': '{count} ఈరోజు',
    'countOverdue': '{count} గడువు మించినవి',
    'countSkipped': '{count} దాటవేయబడింది',
    'progressSemantics':
        '{percentage} శాతం పూర్తయింది, {total}లో {completed} పనులు పూర్తయ్యాయి, {overdue} గడువు మించినవి',
    'reasonValue': 'కారణం {value}',
    'acres': 'ఎకరాలు',
    'minutesShort': 'నిమి',

    // Farm timeline
    'timezoneUnresolvedToday':
        'పొలం సమయ మండలం నిర్ధారించబడలేదు. ఈరోజు నిర్ణయించలేము.',
    'dayActivities': '{count} పనులు',
    'dayCompleted': '{count} పూర్తయినవి',
    'noActivitiesInDay': 'పనులు లేవు',

    // Activity details / history
    'unableUpdateActivity': 'ఈ పనిని నవీకరించలేకపోయాం.',
    'whyReopen': 'ఇది పొరపాటున ఎందుకు పూర్తయింది?',
    'correctionHint': 'చిన్న వివరణ (పని చరిత్రలో సేవ్ అవుతుంది)',
    'recordedDateChange': 'నమోదైన తేదీ {previous} → {new}',
    'reasonLabel': 'కారణం: {value}',
    'byValue': '{value} ద్వారా',
    'eventRescheduled': 'తేదీ మార్చబడింది',
    'eventRestored': 'పునరుద్ధరించబడింది',
    'eventReopened': 'తిరిగి తెరవబడింది',
    'eventCorrected': 'సరిచేయబడింది',
    'eventUpdated': 'నవీకరించబడింది',
    'activityUnavailable': 'ఈ పని ఇప్పుడు అందుబాటులో లేదు.',
    'activityUnavailableHint':
        'ఇది తొలగించబడి ఉండవచ్చు లేదా మరొక ఖాతాకు చెంది ఉండవచ్చు.',
    'goHome': 'హోమ్‌కు వెళ్లండి',
    'lastSyncedTime': 'చివరిగా సమకాలీకరించినది {time}',
    'noSavedData': 'సేవ్ చేసిన డేటా లేదు',
    'unableRefresh': 'రిఫ్రెష్ చేయలేకపోయాం',
    'cropStatus': 'పంట స్థితి',
    'estimatedTime': 'అంచనా సమయం',
    'noRecordedChanges': 'ఇంకా నమోదైన మార్పులు లేవు.',
    'unableHistory': 'చరిత్ర లోడ్ చేయలేకపోయాం.',

    // Schedule review
    'unableLoadSchedule': 'ఈ పంట షెడ్యూల్ లోడ్ చేయలేకపోయాం.',
    'aiUnavailableManual':
        'AI తేదీ మార్పు అందుబాటులో లేదు. మీరు స్వయంగా మార్చుకోవచ్చు.',
    'unchanged': '(మారలేదు)',

    // Conflict review
    'notFound': 'కనుగొనబడలేదు',
    'activityGoneServer':
        'ఈ పని ఇక సర్వర్‌లో లేదు. సర్వర్ స్థితిని ఉంచండి లేదా ఆఫ్లైన్ మార్పును రద్దు చేయండి.',

    // Farm history
    'historyInfo':
        'కోత తీసుకున్న మరియు రద్దు చేసిన పంటలు మీ రికార్డుల కోసం ఉంచబడతాయి. అవి ప్రస్తుత పొలం పురోగతికి లెక్కించబడవు మరియు ఇక రిమైండర్లు సృష్టించవు.',
    'noCropHistory': 'ఇంకా పంట చరిత్ర లేదు',
    'noCropHistoryHint': 'పంట కోత లేదా రద్దు తర్వాత ఇక్కడ కనిపిస్తుంది.',
    'harvested': 'కోత తీసుకున్నది',
    'cancelled': 'రద్దు చేయబడింది',
    'historySummary':
        '{completed} పూర్తి · {skipped} దాటవేసినవి · {total} పనులు',

    // Notification preferences extras
    'quietHoursStart': 'నిశ్శబ్ద సమయం · ప్రారంభం',
    'quietHoursEnd': 'నిశ్శబ్ద సమయం · ముగింపు',
    'done': 'పూర్తయింది',

    // Profile / settings
    'farmer': 'రైతు',
    'mobileNumber': 'మొబైల్ నంబర్',
    'profile': 'ప్రొఫైల్',
    'account': 'ఖాతా',
    'personalInformation': 'వ్యక్తిగత సమాచారం',
    'personalInformationHint': 'పేరు, భాష మరియు అనుభవం',
    'accountSecurity': 'ఖాతా భద్రత',
    'accountSecurityHint': 'పాస్‌వర్డ్ మరియు సైన్-ఇన్',
    'support': 'సహాయం',
    'helpSupport': 'సహాయం మరియు మద్దతు',
    'helpSupportHint': 'మార్గదర్శకాలు మరియు సంప్రదింపు',
    'aboutApp': 'FarmMate AI గురించి',
    'versionLabel': 'వెర్షన్ {value}',
    'comingLater': '{label} తదుపరి నవీకరణలో వస్తుంది.',
    'lightHint': 'ఎప్పుడూ లైట్ రూపాన్ని ఉపయోగించండి',
    'darkHint': 'ఎప్పుడూ డార్క్ రూపాన్ని ఉపయోగించండి',
    'systemHint': 'పరికర రూపాన్ని స్వయంచాలకంగా అనుసరించండి',
    'logoutQuestion': 'లాగ్ అవుట్ చేయాలా?',
    'logoutPending':
        'మీకు {count} సింక్ కాని మార్పు(లు) ఉన్నాయి. అవి ఈ పరికరంలో ఈ ఖాతా కోసం సేవ్ అయి, మళ్లీ సైన్ ఇన్ చేసినప్పుడు సింక్ అవుతాయి.',
    'logoutMessage': 'FarmMate AI ఉపయోగించడానికి మళ్లీ సైన్ ఇన్ చేయాలి.',
    'cancel': 'రద్దు చేయండి',
    'logout': 'లాగ్ అవుట్',
    'notificationsRowHint': 'రిమైండర్లు, వాతావరణం మరియు రోజువారీ సారాంశం',

    // Edit profile
    'editProfile': 'ప్రొఫైల్ సవరించండి',
    'farmingProfile': 'వ్యవసాయ ప్రొఫైల్',
    'preferredLanguage': 'ఇష్టపడే భాష',
    'farmingExperience': 'వ్యవసాయ అనుభవం',
    'years': 'సంవత్సరాలు',
    'updateFarmingProfile': 'మీ వ్యవసాయ ప్రొఫైల్‌ను నవీకరించండి',
    'profileUpdated': 'ప్రొఫైల్ విజయవంతంగా నవీకరించబడింది.',
    'profileNotFound': 'రైతు ప్రొఫైల్ కనుగొనబడలేదు.',
    'name': 'పేరు',

    // Priority / skip-reason labels
    'priorityLow': 'ఐచ్ఛికం',
    'priorityMedium': 'సిఫార్సు',
    'priorityHigh': 'ముఖ్యం',
    'priorityCritical': 'కీలకం',
    'skipReasonRain': 'వర్షం లేదా వాతావరణం',
    'skipReasonNotRequired': 'పని అవసరం లేదు',
    'skipReasonResources': 'వనరులు అందుబాటులో లేవు',
    'skipReasonLabour': 'కూలీలు అందుబాటులో లేరు',
    'skipReasonMissedWindow': 'సరైన సమయం దాటిపోయింది',
    'skipReasonOther': 'మరో కారణం',
  },
  'hi': {
    // Shared task keys translated here
    'reminderTime': 'अनुस्मारक समय',
    'appName': 'FarmMate AI',
    'selectDate': 'कार्य देखने के लिए तिथि चुनें।',
    'noActivitiesOn': '{date} को कोई कार्य नहीं।',
    'farmLocationUnresolved':
        'खेत का स्थान तय नहीं है। खेत का स्थान अपडेट होने तक आज और अतिदेय तिथियाँ उपलब्ध नहीं हो सकतीं।',
    'daysOverdue': '{count} दिन अतिदेय',
    'oneDayOverdue': '1 दिन अतिदेय',
    'actualStart': 'वास्तविक शुरुआत',
    'purpose': 'उद्देश्य',
    'instructions': 'निर्देश और सावधानियाँ',
    'skipRecord': 'छोड़ने का रिकॉर्ड',
    'skipReason': 'छोड़ने का कारण',
    'noReasonRecorded': 'कोई कारण दर्ज नहीं',
    'manageRemainingSubtitle':
        'इस फसल के बाकी शेड्यूल को कैसे प्रबंधित करना चाहेंगे?',
    'rescheduleAi': 'AI से पुनर्निर्धारित करें',
    'rescheduleAiSubtitle':
        'FarmMate समीक्षा के लिए नई तिथियाँ सुझाता है। आपकी पुष्टि तक कुछ नहीं बदलता।',
    'rescheduleManual': 'स्वयं तिथियाँ बदलें',
    'rescheduleManualSubtitle':
        'बाकी तिथियाँ स्वयं संपादित करें और एक साथ सहेजें।',
    'keepSchedule': 'बाकी शेड्यूल वैसा ही रखें',
    'keepScheduleSubtitle': 'केवल बदला गया कार्य अपडेट होता है।',
    'whenCompleted': 'यह कब पूरा हुआ?',
    'newScheduledDate': 'नई निर्धारित तिथि',
    'correctRecordedDate': 'दर्ज तिथि सुधारें',
    'whyCorrect': 'इसे क्यों सुधारा जा रहा है?',
    'whySkip': 'इसे क्यों छोड़ रहे हैं?',
    'criticalSkipWarning':
        'यह महत्वपूर्ण कार्य है। इसे छोड़ने से फसल प्रभावित हो सकती है।',
    'tellUs': 'बताएँ क्या हुआ',
    'skipActivity': 'कार्य छोड़ें',
    'todayQuick': 'आज',
    'yesterday': 'कल',
    'useDate': '{date} चुनें',
    'aiScheduleReview': 'AI शेड्यूल समीक्षा',
    'editSchedule': 'शेड्यूल संपादित करें',
    'revision': 'संशोधन {value}',
    'noChangesAi': 'AI को कोई ज़रूरी बदलाव नहीं मिला।',
    'applyAi': 'AI शेड्यूल लागू करें',
    'editDates': 'तिथियाँ संपादित करें',
    'preview': 'पूर्वावलोकन',
    'saveChanges': 'बदलाव सहेजें',
    'noOpenActivities': 'इस फसल के लिए कोई खुला कार्य नहीं बचा।',
    'changesValid': 'बदलाव मान्य हैं।',
    'estimatedHarvest': 'अनुमानित कटाई: {previous} → {proposed} (केवल अनुमान)',
    'modified': 'बदला गया',
    'was': 'पहले {date}',
    'marking': 'चिह्नित हो रहा है...',
    'noUnread': 'कोई अपठित सूचना नहीं',
    'noNotifications': 'अभी कोई सूचना नहीं',
    'notificationsHint':
        'कार्य अनुस्मारक, मौसम चेतावनी और AI सलाह यहाँ दिखेंगी।',
    'todayUpper': 'आज',
    'yesterdayUpper': 'कल',
    'earlier': 'पहले',
    'notificationPreferences': 'सूचना सेटिंग्स',
    'dailySummaries': 'दैनिक सारांश',
    'morningBriefing': 'सुबह की जानकारी',
    'morningBriefingHint': 'दिन की छोटी योजना, हर सुबह एक बार।',
    'eveningSummary': 'शाम का सारांश',
    'eveningSummaryHint': 'बाकी कामों का वैकल्पिक सारांश।',
    'activityReminders': 'कार्य अनुस्मारक',
    'activityRemindersHint': 'कार्यों के लिए पहले और उसी दिन के अनुस्मारक।',
    'advanceReminder': 'पहले अनुस्मारक',
    'advanceReminderValue': '{count} दिन पहले',
    'defaultReminderTime': 'डिफ़ॉल्ट अनुस्मारक समय',
    'agriculturalAlerts': 'कृषि चेतावनियाँ',
    'cropStageAlerts': 'फसल चरण चेतावनियाँ',
    'overdueAlerts': 'अतिदेय चेतावनियाँ',
    'weatherAlerts': 'प्रासंगिक मौसम चेतावनियाँ',
    'aiRecommendations': 'AI सुझाव',
    'harvestReminders': 'कटाई अनुस्मारक',
    'delivery': 'डिलीवरी',
    'quietHours': 'शांत समय',
    'quietHoursHint': 'इन समयों में सूचनाएँ रोकें।',
    'quietHoursRange': '{start} से {end} तक',
    'sound': 'ध्वनि',
    'vibration': 'कंपन',
    'systemPermission': 'सिस्टम अनुमति',
    'permissionGranted': 'अनुमत',
    'permissionDenied': 'अनुमत नहीं',
    'permissionUnknown': 'अज्ञात',
    'permissionHint': 'आप इसे कभी भी डिवाइस सेटिंग्स में बदल सकते हैं।',
    'preferencesSaved': 'सूचना सेटिंग्स सहेजी गईं।',
    'unableSave': 'सहेज नहीं सके। पुनः प्रयास करें।',
    'english': 'English',
    'telugu': 'తెలుగు',
    'hindi': 'हिन्दी',
    'keepMine': 'मेरा बदलाव रखें',
    'keepServer': 'सहेजा सर्वर स्थिति रखें',
    'reviewAnotherDate': 'दूसरी तिथि चुनें',
    'resolveLater': 'बाद में हल करें',
    'conflictTitle': 'बदलाव टकराव',
    'conflictSubtitle': 'शेड्यूल कहीं और बदलने के कारण यह बदलाव सिंक नहीं हुआ।',
    'yourOfflineChange': 'आपका ऑफ़लाइन बदलाव',
    'serverState': 'नई सर्वर स्थिति',
    'cachedState': 'मूल रूप से कैश्ड',
    'conflictReason': 'कारण',
    'keepMineInvalid': 'यह बदलाव अब वैसे लागू नहीं हो सकता।',
    'reviewLifecycleFirst':
        'सर्वर पर कार्य पूरा या छोड़ा गया। चुनने से पहले समीक्षा करें।',
    'conflictOfflineUnavailable':
        'आप ऑफ़लाइन हैं और सहेजी गई सर्वर प्रति उपलब्ध नहीं है। आप इसे बाद में भी हल कर सकते हैं।',
    'conflictOfflineReapply':
        'अपना बदलाव फिर लागू करने या नई तिथि चुनने के लिए इंटरनेट से जुड़ें।',
    'conflictRecheckNote':
        'आपकी पसंद सहेजने से पहले सर्वर फिर से जाँचा जाता है।',
    'conflictResolutionFailed':
        'यह बदलाव हल नहीं हो सका। नई सर्वर स्थिति देखकर फिर प्रयास करें।',
    'conflictExplainRevision':
        'यह कार्य किसी अन्य डिवाइस पर बदला। चुनने से पहले दोनों संस्करणों की तुलना करें।',
    'conflictExplainDeleted':
        'यह कार्य सर्वर पर हटा दिया गया। सर्वर स्थिति रखें या बाद में समीक्षा करें।',
    'conflictExplainCropClosed':
        'यह फसल कटाई या रद्द हो चुकी है, इसलिए उसकी योजना अब नहीं बदली जा सकती।',
    'conflictExplainPermission':
        'अब आपके पास इस कार्य को बदलने की अनुमति नहीं है।',
    'conflictExplainValidation':
        'सर्वर अब इस बदलाव को इस रूप में स्वीकार नहीं करता।',
    'conflictExplainAuthentication':
        'आपका सत्र समाप्त हो गया। यह बदलाव लागू करने से पहले फिर साइन इन करें।',
    'conflictExplainConnectivity':
        'आप ऑफ़लाइन हैं। अभी समीक्षा करें और कनेक्ट होने पर बदलाव लागू करें।',
    'conflictExplainUnknown':
        'यह सहेजा बदलाव सर्वर से मेल नहीं खाया। चुनने से पहले दोनों संस्करण देखें।',
    'discard': 'हटाएँ',

    // Dashboard / progress
    'primaryBadge': 'मुख्य',
    'activitiesDone': '{total} में से {completed} कार्य पूरे',
    'countToday': '{count} आज',
    'countOverdue': '{count} अतिदेय',
    'countSkipped': '{count} छोड़े गए',
    'progressSemantics':
        '{percentage} प्रतिशत पूर्ण, {total} में से {completed} कार्य पूरे, {overdue} अतिदेय',
    'reasonValue': 'कारण {value}',
    'acres': 'एकड़',
    'minutesShort': 'मिनट',

    // Farm timeline
    'timezoneUnresolvedToday':
        'खेत का समय क्षेत्र तय नहीं है। आज निर्धारित नहीं किया जा सकता।',
    'dayActivities': '{count} कार्य',
    'dayCompleted': '{count} पूर्ण',
    'noActivitiesInDay': 'कोई कार्य नहीं',

    // Activity details / history
    'unableUpdateActivity': 'यह कार्य अपडेट नहीं हो सका।',
    'whyReopen': 'यह गलती से क्यों पूरा हुआ?',
    'correctionHint': 'छोटा विवरण (कार्य इतिहास में सहेजा जाएगा)',
    'recordedDateChange': 'दर्ज तिथि {previous} → {new}',
    'reasonLabel': 'कारण: {value}',
    'byValue': '{value} द्वारा',
    'eventRescheduled': 'पुनर्निर्धारित',
    'eventRestored': 'पुनर्स्थापित',
    'eventReopened': 'फिर खोला',
    'eventCorrected': 'सुधारा गया',
    'eventUpdated': 'अपडेट',
    'activityUnavailable': 'यह कार्य अब उपलब्ध नहीं है।',
    'activityUnavailableHint':
        'हो सकता है इसे हटा दिया गया हो या यह किसी दूसरे खाते का हो।',
    'goHome': 'होम पर जाएँ',
    'lastSyncedTime': 'अंतिम बार सिंक {time}',
    'noSavedData': 'कोई सहेजा डेटा नहीं',
    'unableRefresh': 'रीफ़्रेश नहीं हो सका',
    'cropStatus': 'फसल स्थिति',
    'estimatedTime': 'अनुमानित समय',
    'noRecordedChanges': 'अभी कोई दर्ज बदलाव नहीं।',
    'unableHistory': 'इतिहास लोड नहीं हो सका।',

    // Schedule review
    'unableLoadSchedule': 'यह फसल शेड्यूल लोड नहीं हो सका।',
    'aiUnavailableManual':
        'AI पुनर्निर्धारण उपलब्ध नहीं। आप स्वयं भी बदल सकते हैं।',
    'unchanged': '(अपरिवर्तित)',

    // Conflict review
    'notFound': 'नहीं मिला',
    'activityGoneServer':
        'यह कार्य अब सर्वर पर नहीं है। सर्वर स्थिति रखें या ऑफ़लाइन बदलाव रद्द करें।',

    // Farm history
    'historyInfo':
        'कटाई की गई और रद्द फसलें आपके रिकॉर्ड के लिए रखी जाती हैं। वे वर्तमान खेत प्रगति में नहीं गिनी जातीं और अब अनुस्मारक नहीं बनातीं।',
    'noCropHistory': 'अभी कोई फसल इतिहास नहीं',
    'noCropHistoryHint': 'फसल कटाई या रद्द होने के बाद यहाँ दिखती है।',
    'harvested': 'कटाई हो गई',
    'cancelled': 'रद्द',
    'historySummary': '{completed} पूर्ण · {skipped} छोड़े · {total} कार्य',

    // Notification preferences extras
    'quietHoursStart': 'शांत समय · शुरुआत',
    'quietHoursEnd': 'शांत समय · अंत',
    'done': 'हो गया',

    // Profile / settings
    'farmer': 'किसान',
    'mobileNumber': 'मोबाइल नंबर',
    'profile': 'प्रोफ़ाइल',
    'account': 'खाता',
    'personalInformation': 'व्यक्तिगत जानकारी',
    'personalInformationHint': 'नाम, भाषा और अनुभव',
    'accountSecurity': 'खाता सुरक्षा',
    'accountSecurityHint': 'पासवर्ड और साइन-इन',
    'support': 'सहायता',
    'helpSupport': 'मदद और सहायता',
    'helpSupportHint': 'गाइड और संपर्क',
    'aboutApp': 'FarmMate AI के बारे में',
    'versionLabel': 'संस्करण {value}',
    'comingLater': '{label} अगले अपडेट में आएगा।',
    'lightHint': 'हमेशा लाइट रूप दिखाएँ',
    'darkHint': 'हमेशा डार्क रूप दिखाएँ',
    'systemHint': 'डिवाइस रूप का स्वतः पालन करें',
    'logoutQuestion': 'लॉग आउट करें?',
    'logoutPending':
        'आपके {count} बिना सिंक बदलाव हैं। वे इस डिवाइस पर इस खाते के लिए सहेजे रहेंगे और दोबारा साइन इन करने पर सिंक होंगे।',
    'logoutMessage': 'FarmMate AI उपयोग करने के लिए दोबारा साइन इन करना होगा।',
    'cancel': 'रद्द करें',
    'logout': 'लॉग आउट',
    'notificationsRowHint': 'अनुस्मारक, मौसम और दैनिक जानकारी',

    // Edit profile
    'editProfile': 'प्रोफ़ाइल संपादित करें',
    'farmingProfile': 'खेती प्रोफ़ाइल',
    'preferredLanguage': 'पसंदीदा भाषा',
    'farmingExperience': 'खेती का अनुभव',
    'years': 'वर्ष',
    'updateFarmingProfile': 'अपनी खेती प्रोफ़ाइल अपडेट करें',
    'profileUpdated': 'प्रोफ़ाइल सफलतापूर्वक अपडेट हुई।',
    'profileNotFound': 'किसान प्रोफ़ाइल नहीं मिली।',
    'name': 'नाम',

    // Priority / skip-reason labels
    'priorityLow': 'वैकल्पिक',
    'priorityMedium': 'अनुशंसित',
    'priorityHigh': 'महत्वपूर्ण',
    'priorityCritical': 'अति महत्वपूर्ण',
    'skipReasonRain': 'बारिश या मौसम',
    'skipReasonNotRequired': 'कार्य आवश्यक नहीं',
    'skipReasonResources': 'संसाधन उपलब्ध नहीं',
    'skipReasonLabour': 'मजदूर उपलब्ध नहीं',
    'skipReasonMissedWindow': 'उपयुक्त समय चूक गया',
    'skipReasonOther': 'अन्य कारण',
  },
};

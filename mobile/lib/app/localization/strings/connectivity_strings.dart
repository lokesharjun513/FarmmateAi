/// Connectivity, connection-required and sync-feedback strings.
///
/// FarmMate AI is an online-first product: these strings describe whether the
/// service is reachable. They never claim that cached data is live and never
/// present a local save as a confirmed server result.
const Map<String, Map<String, String>> connectivityStrings = {
  'en': {
    // Animated connection experience (emotional headline stays constant)
    'connHeadline': 'A Farmer Is Never Alone.',
    'connBody': "Every seed. Every season. We're with you.",
    'connOfflineStatus':
        "You're offline right now. We'll reconnect when your internet returns.",
    'connReadyStatus': 'Connected to FarmMate AI.',
    'connStatus0': 'Connecting to FarmMate...',
    'connStatus1': 'Preparing your farm assistant...',
    'connStatus2': 'Getting everything ready for you...',
    'connStatus3': 'Thank you for your patience...',
    'connStatus4': "Still connecting. We're here with you.",
    'connStatusExtended':
        'FarmMate is taking longer than expected. Please try again.',

    // Connection required (no network)
    'connNotConnectedTitle': "You're not connected",
    'connNotConnectedBody':
        'Turn on mobile data or connect to Wi-Fi to continue using FarmMate AI.',
    'connSupporting': 'Live weather · AI insights · Farm management',
    'connTryAgain': 'Try Again',
    'connNetworkSettings': 'Network Settings',
    'connAutoReconnect': 'Automatically reconnects when internet is available.',
    'connChecking': 'Checking connection...',
    'connReconnecting': 'Reconnecting...',
    'connRetryIn': 'Retrying in {count}s',

    // Backend / service unavailable
    'connServiceUnavailableTitle':
        'FarmMate AI is taking longer than expected',
    'connServiceUnavailableBody':
        'Your internet works, but the FarmMate service is not responding yet. You can try again when you are ready.',
    'connServiceWaking':
        'The service may take a moment to start. It is retried automatically.',

    // Network settings fallback
    'connNetworkSettingsTitle': 'Network settings',
    'connNetworkSettingsHint':
        'Open your device settings and turn on mobile data or Wi-Fi, then return to FarmMate AI.',
    'connOpenSettings': 'Open settings',

    // Contextual sync feedback (never a fake success)
    'syncSaving': 'Saving your changes',
    'syncReconnecting': 'Reconnecting',
    'syncCheckingSaved': 'Checking your saved change',
    'syncChangeSaved': 'Change saved',
    'syncNeedsReview': 'Needs your review',
    'syncUnableSave': 'Unable to save. Please try again.',

    // Saved-change context (review sheet and activity badges)
    'pendingBadge': 'Waiting to sync',
    'conflictBadge': 'Needs review',
    'failedBadge': 'Not synced',
    'authBadge': 'Sign in to sync',
    'savedLocally': 'Saved on this device. It will sync when you are online.',
    'review': 'Review',
    'signIn': 'Sign in',
    'pendingChangesSubtitle':
        'Changes saved on this device sync when you are back online.',
    'pendingRetryAfter':
        'The server asked to wait before retrying. It will retry automatically.',
    'syncNow': 'Sync now',
    'pendingEmpty': 'No saved changes',
    'pendingDiscardTitle': 'Discard this saved change?',
    'pendingDiscardBody':
        'The change is removed from this device. The server keeps its current state.',
    'pendingKeep': 'Keep',
    'pendingAuth': 'Sign in needed',
    'pendingSignInStays':
        'You will sign in again. Saved changes remain on this device for this account.',
    'pendingConflict': 'Needs review',
    'pendingConflictHint':
        'Compare your saved change with the latest server state.',
    'pendingAuthHint':
        'Sign in again to sync. Your saved changes stay on this device.',
    'pendingPermanent': 'Could not sync',
    'pendingPermanentHint':
        'This change cannot be applied automatically. Review it and discard it if it is no longer needed.',
    'pendingDependency': 'Waiting for another change',
    'pendingDependencyHint': 'It runs after the change it depends on.',
    'pendingRetryWaiting': 'Waiting to retry',
    'pendingSyncing': 'Syncing',
    'pendingWaitingInternet': 'Waiting for internet',
    'pendingSavedAt': 'Saved {time}',
    'pendingActionComplete': 'Completed activity',
    'pendingActionSkip': 'Skipped activity',
    'pendingActionReschedule': 'Changed activity date',

    // Ask AI
    'askAiOffline': 'New AI answers need internet. Your conversation is kept.',
    'askAiQuestionKept': 'Your question was kept. Try again when connected.',

    // Reminders
    'remindersLocalOnly':
        'Reminders on this device are local notifications, not confirmed push messages.',
  },
  'te': {
    // Animated connection experience (emotional headline stays constant)
    'connHeadline': 'రైతు ఎప్పుడూ ఒంటరి కాదు.',
    'connBody': 'ప్రతి విత్తనంలో, ప్రతి పంట కాలంలో మీకు తోడుగా ఉంటాం.',
    'connOfflineStatus':
        'మీ ఇంటర్నెట్ ఇప్పుడు అందుబాటులో లేదు. ఇంటర్నెట్ తిరిగి వచ్చినప్పుడు మేము స్వయంచాలకంగా కనెక్ట్ అవుతాం.',
    'connReadyStatus': 'FarmMate AIకి కనెక్ట్ అయ్యారు.',
    'connStatus0': 'FarmMateకి కనెక్ట్ అవుతోంది...',
    'connStatus1': 'మీ పొలం సహాయకుడిని సిద్ధం చేస్తోంది...',
    'connStatus2': 'మీ కోసం అన్నీ సిద్ధం చేస్తోంది...',
    'connStatus3': 'మీ ఓర్పుకు ధన్యవాదాలు...',
    'connStatus4': 'ఇంకా కనెక్ట్ అవుతోంది. మేము మీతో ఉన్నాం.',
    'connStatusExtended':
        'FarmMateకి కనెక్ట్ కావడానికి ఎక్కువ సమయం పడుతోంది. దయచేసి మళ్లీ ప్రయత్నించండి.',

    // Connection required (no network)
    'connNotConnectedTitle': 'మీరు కనెక్ట్ అయి లేరు',
    'connNotConnectedBody':
        'FarmMate AI ఉపయోగించడానికి మొబైల్ డేటా ఆన్ చేయండి లేదా Wi-Fiకి కనెక్ట్ అవ్వండి.',
    'connSupporting': 'ప్రత్యక్ష వాతావరణం · AI అంతర్దృష్టులు · పొలం నిర్వహణ',
    'connTryAgain': 'మళ్లీ ప్రయత్నించండి',
    'connNetworkSettings': 'నెట్‌వర్క్ సెట్టింగ్‌లు',
    'connAutoReconnect':
        'ఇంటర్నెట్ అందుబాటులో ఉన్నప్పుడు స్వయంచాలకంగా మళ్లీ కనెక్ట్ అవుతుంది.',
    'connChecking': 'కనెక్షన్ తనిఖీ చేస్తోంది...',
    'connReconnecting': 'మళ్లీ కనెక్ట్ అవుతోంది...',
    'connRetryIn': '{count}సె తర్వాత మళ్లీ ప్రయత్నిస్తుంది',

    // Backend / service unavailable
    'connServiceUnavailableTitle':
        'FarmMate AIకి కనెక్ట్ కావడానికి ఎక్కువ సమయం పడుతోంది',
    'connServiceUnavailableBody':
        'మీ ఇంటర్నెట్ పనిచేస్తోంది, కానీ FarmMate సేవ ఇంకా స్పందించడం లేదు. సిద్ధంగా ఉన్నప్పుడు మళ్లీ ప్రయత్నించండి.',
    'connServiceWaking':
        'సేవ ప్రారంభం కావడానికి కొంత సమయం పట్టవచ్చు. స్వయంచాలకంగా మళ్లీ ప్రయత్నిస్తుంది.',

    // Network settings fallback
    'connNetworkSettingsTitle': 'నెట్‌వర్క్ సెట్టింగ్‌లు',
    'connNetworkSettingsHint':
        'మీ పరికర సెట్టింగ్‌లను తెరిచి మొబైల్ డేటా లేదా Wi-Fi ఆన్ చేసి, తిరిగి FarmMate AIకి రండి.',
    'connOpenSettings': 'సెట్టింగ్‌లు తెరవండి',

    // Contextual sync feedback (never a fake success)
    'syncSaving': 'మీ మార్పులు సేవ్ అవుతున్నాయి',
    'syncReconnecting': 'మళ్లీ కనెక్ట్ అవుతోంది',
    'syncCheckingSaved': 'మీ సేవ్ చేసిన మార్పు తనిఖీ అవుతోంది',
    'syncChangeSaved': 'మార్పు సేవ్ అయింది',
    'syncNeedsReview': 'మీ సమీక్ష అవసరం',
    'syncUnableSave': 'సేవ్ చేయలేకపోయాం. మళ్లీ ప్రయత్నించండి.',

    // Saved-change context (review sheet and activity badges)
    'pendingBadge': 'సింక్ కోసం వేచి ఉంది',
    'conflictBadge': 'సమీక్ష అవసరం',
    'failedBadge': 'సింక్ కాలేదు',
    'authBadge': 'సింక్ కోసం సైన్ ఇన్',
    'savedLocally':
        'ఈ పరికరంలో సేవ్ అయింది. ఆన్లైన్ అయినప్పుడు సింక్ అవుతుంది.',
    'review': 'సమీక్షించండి',
    'signIn': 'సైన్ ఇన్',
    'pendingChangesSubtitle':
        'ఈ పరికరంలో సేవ్ అయిన మార్పులు ఆన్లైన్ అయినప్పుడు సింక్ అవుతాయి.',
    'pendingRetryAfter':
        'సర్వర్ కొంతసేపు ఆగమని కోరింది. స్వయంచాలకంగా మళ్లీ ప్రయత్నిస్తుంది.',
    'syncNow': 'ఇప్పుడే సింక్ చేయండి',
    'pendingEmpty': 'సేవ్ చేసిన మార్పులు లేవు',
    'pendingDiscardTitle': 'ఈ సేవ్ చేసిన మార్పును తొలగించాలా?',
    'pendingDiscardBody':
        'ఈ మార్పు పరికరం నుండి తొలగించబడుతుంది. సర్వర్ ప్రస్తుత స్థితిని ఉంచుతుంది.',
    'pendingKeep': 'ఉంచండి',
    'pendingAuth': 'సైన్ ఇన్ అవసరం',
    'pendingSignInStays':
        'మళ్లీ సైన్ ఇన్ చేస్తారు. ఈ ఖాతా కోసం సేవ్ చేసిన మార్పులు ఈ పరికరంలో ఉంటాయి.',
    'pendingConflict': 'సమీక్ష అవసరం',
    'pendingConflictHint':
        'మీ సేవ్ చేసిన మార్పును తాజా సర్వర్ స్థితితో పోల్చండి.',
    'pendingAuthHint':
        'సింక్ చేయడానికి మళ్లీ సైన్ ఇన్ చేయండి. మీ సేవ్ చేసిన మార్పులు ఈ పరికరంలో ఉంటాయి.',
    'pendingPermanent': 'సింక్ కాలేదు',
    'pendingPermanentHint':
        'ఈ మార్పు స్వయంచాలకంగా వర్తించబడదు. సమీక్షించి, అవసరం లేకపోతే తొలగించండి.',
    'pendingDependency': 'మరో మార్పు కోసం వేచి ఉంది',
    'pendingDependencyHint': 'ఇది ఆధారపడిన మార్పు తర్వాత నడుస్తుంది.',
    'pendingRetryWaiting': 'మళ్లీ ప్రయత్నించడానికి వేచి ఉంది',
    'pendingSyncing': 'సింక్ అవుతోంది',
    'pendingWaitingInternet': 'ఇంటర్నెట్ కోసం వేచి ఉంది',
    'pendingSavedAt': '{time}న సేవ్ చేయబడింది',
    'pendingActionComplete': 'పని పూర్తి చేయబడింది',
    'pendingActionSkip': 'పని దాటవేయబడింది',
    'pendingActionReschedule': 'పని తేదీ మార్చబడింది',

    // Ask AI
    'askAiOffline': 'కొత్త AI సమాధానాలకు ఇంటర్నెట్ అవసరం. మీ సంభాషణ ఉంచబడింది.',
    'askAiQuestionKept':
        'మీ ప్రశ్న ఉంచబడింది. కనెక్ట్ అయినప్పుడు మళ్లీ ప్రయత్నించండి.',

    // Reminders
    'remindersLocalOnly':
        'ఈ పరికరంలోని రిమైండర్లు స్థానిక నోటిఫికేషన్లు, నిర్ధారిత పుష్ సందేశాలు కావు.',
  },
  'hi': {
    // Animated connection experience (emotional headline stays constant)
    'connHeadline': 'किसान कभी अकेला नहीं होता।',
    'connBody': 'हर बीज, हर मौसम में हम आपके साथ हैं।',
    'connOfflineStatus':
        'आपका इंटरनेट अभी उपलब्ध नहीं है। इंटरनेट लौटने पर हम अपने आप फिर कनेक्ट हो जाएँगे।',
    'connReadyStatus': 'FarmMate AI से कनेक्ट हो गया।',
    'connStatus0': 'FarmMate से कनेक्ट हो रहा है...',
    'connStatus1': 'आपका खेत सहायक तैयार हो रहा है...',
    'connStatus2': 'आपके लिए सब कुछ तैयार किया जा रहा है...',
    'connStatus3': 'आपके धैर्य के लिए धन्यवाद...',
    'connStatus4': 'अभी भी कनेक्ट हो रहा है। हम आपके साथ हैं।',
    'connStatusExtended':
        'FarmMate को कनेक्ट होने में अपेक्षित से अधिक समय लग रहा है। कृपया फिर प्रयास करें।',

    // Connection required (no network)
    'connNotConnectedTitle': 'आप कनेक्ट नहीं हैं',
    'connNotConnectedBody':
        'FarmMate AI का उपयोग जारी रखने के लिए मोबाइल डेटा चालू करें या Wi-Fi से कनेक्ट करें।',
    'connSupporting': 'लाइव मौसम · AI अंतर्दृष्टि · खेत प्रबंधन',
    'connTryAgain': 'फिर प्रयास करें',
    'connNetworkSettings': 'नेटवर्क सेटिंग्स',
    'connAutoReconnect':
        'इंटरनेट उपलब्ध होने पर अपने आप फिर कनेक्ट हो जाता है।',
    'connChecking': 'कनेक्शन जाँचा जा रहा है...',
    'connReconnecting': 'फिर कनेक्ट हो रहा है...',
    'connRetryIn': '{count}सेकंड में फिर प्रयास',

    // Backend / service unavailable
    'connServiceUnavailableTitle': 'FarmMate AI को कनेक्ट होने में अधिक समय लग रहा है',
    'connServiceUnavailableBody':
        'आपका इंटरनेट चल रहा है, लेकिन FarmMate सेवा अभी उत्तर नहीं दे रही है। जब आप तैयार हों, फिर प्रयास करें।',
    'connServiceWaking':
        'सेवा शुरू होने में थोड़ा समय लग सकता है। यह अपने आप फिर प्रयास करता है।',

    // Network settings fallback
    'connNetworkSettingsTitle': 'नेटवर्क सेटिंग्स',
    'connNetworkSettingsHint':
        'अपने डिवाइस की सेटिंग्स खोलें, मोबाइल डेटा या Wi-Fi चालू करें, फिर FarmMate AI पर लौटें।',
    'connOpenSettings': 'सेटिंग्स खोलें',

    // Contextual sync feedback (never a fake success)
    'syncSaving': 'आपके बदलाव सहेजे जा रहे हैं',
    'syncReconnecting': 'फिर कनेक्ट हो रहा है',
    'syncCheckingSaved': 'आपका सहेजा बदलाव जाँचा जा रहा है',
    'syncChangeSaved': 'बदलाव सहेजा गया',
    'syncNeedsReview': 'आपकी समीक्षा आवश्यक',
    'syncUnableSave': 'सहेजा नहीं जा सका। फिर प्रयास करें।',

    // Saved-change context (review sheet and activity badges)
    'pendingBadge': 'सिंक की प्रतीक्षा',
    'conflictBadge': 'समीक्षा आवश्यक',
    'failedBadge': 'सिंक नहीं हुआ',
    'authBadge': 'सिंक के लिए साइन इन',
    'savedLocally': 'इस डिवाइस पर सहेजा गया। ऑनलाइन होने पर सिंक होगा।',
    'review': 'समीक्षा',
    'signIn': 'साइन इन',
    'pendingChangesSubtitle':
        'इस डिवाइस पर सहेजे बदलाव ऑनलाइन होने पर सिंक होते हैं।',
    'pendingRetryAfter':
        'सर्वर ने प्रतीक्षा करने को कहा है। यह अपने आप पुनः प्रयास करेगा।',
    'syncNow': 'अभी सिंक करें',
    'pendingEmpty': 'कोई सहेजा बदलाव नहीं',
    'pendingDiscardTitle': 'यह सहेजा बदलाव हटाएँ?',
    'pendingDiscardBody':
        'बदलाव इस डिवाइस से हट जाएगा। सर्वर अपनी वर्तमान स्थिति रखता है।',
    'pendingKeep': 'रखें',
    'pendingAuth': 'साइन इन आवश्यक',
    'pendingSignInStays':
        'आप फिर साइन इन करेंगे। इस खाते के सहेजे बदलाव इस डिवाइस पर रहेंगे।',
    'pendingConflict': 'समीक्षा आवश्यक',
    'pendingConflictHint':
        'अपना सहेजा बदलाव नवीनतम सर्वर स्थिति से तुलना करें।',
    'pendingAuthHint':
        'सिंक करने के लिए फिर साइन इन करें। सहेजे बदलाव इस डिवाइस पर रहते हैं।',
    'pendingPermanent': 'सिंक नहीं हो सका',
    'pendingPermanentHint':
        'यह बदलाव अपने आप लागू नहीं हो सकता। इसे देखें और जरूरत न हो तो हटा दें।',
    'pendingDependency': 'दूसरे बदलाव की प्रतीक्षा',
    'pendingDependencyHint': 'यह उस बदलाव के बाद चलेगा जिस पर यह निर्भर है।',
    'pendingRetryWaiting': 'पुनः प्रयास की प्रतीक्षा',
    'pendingSyncing': 'सिंक हो रहा है',
    'pendingWaitingInternet': 'इंटरनेट की प्रतीक्षा',
    'pendingSavedAt': '{time} पर सहेजा',
    'pendingActionComplete': 'कार्य पूर्ण किया',
    'pendingActionSkip': 'कार्य छोड़ा',
    'pendingActionReschedule': 'कार्य की तिथि बदली',

    // Ask AI
    'askAiOffline':
        'नए AI उत्तरों के लिए इंटरनेट चाहिए। आपकी बातचीत सहेजी रहती है।',
    'askAiQuestionKept': 'आपका प्रश्न सहेजा गया। जुड़ने पर फिर प्रयास करें।',

    // Reminders
    'remindersLocalOnly':
        'इस डिवाइस के रिमाइंडर स्थानीय सूचनाएँ हैं, पुष्ट पुश संदेश नहीं।',
  },
};

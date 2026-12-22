/// Auth screen strings (splash, login, registration, OTP, password reset).
///
/// Keys are shared across languages; missing entries fall back to English.
const Map<String, Map<String, String>> authStrings = {
  'en': {
    // Shared
    'authGoBack': 'Go back',
    'authErrorSemantics': 'Authentication error',
    'authChipFarming': 'Farming',
    'authChipIntelligence': 'Intelligence',
    'authChipSimplicity': 'Simplicity',
    'authShowPassword': 'Show password',
    'authHidePassword': 'Hide password',
    'authEmailSemantics': 'email {email}',
    'authEmailAddress': 'Email address',
    'authMobileNumber': 'Mobile number',
    'authPassword': 'Password',
    'authFullName': 'Full name',
    'authSignIn': 'Sign in',
    'authSigningIn': 'Signing in...',
    'authVerifyCode': 'Verify Code',
    'authVerifying': 'Verifying...',
    'authSendOtp': 'Send OTP',
    'authResendCode': 'Resend code',
    'authSendCode': 'Send code',
    'authBackToLogin': 'Back to login',
    'authEmailOrMobile': 'Email or mobile number',
    'authIdentifierEmpty': 'Please enter your email or mobile number',
    'authIdentifierInvalid': 'Enter a valid email or 10-digit mobile number',
    'authPasswordMinLength': 'Password must be at least 8 characters',
    'authConfirmPasswordEmpty': 'Please confirm your password',
    'authPasswordEmpty': 'Please enter your password',
    'authPasswordsMismatch': 'Passwords do not match',
    'authEnterCodeSentTo': 'Enter the verification code sent to',
    'authEnterCodeRegistered':
        'Enter the verification code sent to your registered email.',
    'authResendIn': 'Resend code in 00:{seconds}',
    'authDeliveryDisabled':
        'Email delivery is currently unavailable. Please try again later.',
    'authWaitBeforeResend': 'Please wait before requesting another code.',
    'authPleaseWait': 'Please wait...',
    'authOk': 'OK',

    // Splash
    'splashTagline': 'Smarter decisions, healthier harvests.',
    'splashBrandValues': 'FARMING • INTELLIGENCE • SIMPLICITY',
    'splashRestoringSession': 'Restoring your session',
    'splashWelcomeBack': 'Welcome back',
    'splashPreparing': 'Preparing your experience',

    // Login
    'loginTitle': 'Welcome back',
    'loginSubtitle': 'Sign in to continue caring for your farm.',
    'loginIdentifierHint': 'Enter your email or mobile',
    'loginPasswordHint': 'Enter your password',
    'loginForgotPassword': 'Forgot password?',
    'loginNoAccount': 'New to FarmMate?',
    'loginErrorSemantics': 'Login error',

    // Register
    'registerTitle': 'Create your account',
    'registerSubtitle': 'A few details to personalise your farming experience.',
    'registerSectionDetails': 'Your details',
    'registerSectionSecurity': 'Secure your account',
    'registerFullNameHint': 'Enter your full name',
    'registerFullNameShort': 'Full name must be at least 3 characters',
    'registerMobileHint': '10-digit mobile number',
    'registerMobileInvalid': 'Mobile number must be exactly 10 digits',
    'registerEmailHint': 'name@example.com',
    'registerEmailEmpty': 'Please enter your email address',
    'registerEmailInvalid': 'Please enter a valid email address',
    'registerPasswordHint': 'At least 8 characters',
    'registerConfirmLabel': 'Confirm password',
    'registerConfirmHint': 'Re-enter your password',
    'registerCreateAccount': 'Create account',
    'registerCreatingAccount': 'Creating account...',
    'registerErrorSemantics': 'Registration error',
    'registerPasswordStrength': 'Password strength',
    'registerStrengthSemantics': 'Password strength: {strength}',
    'registerStrengthWeak': 'Weak',
    'registerStrengthGood': 'Good',
    'registerStrengthStrong': 'Strong',
    'registerPasswordsMatch': 'Passwords match',
    'registerHaveAccount': 'Already have an account?',
    'registerShowConfirmPassword': 'Show confirmation password',
    'registerHideConfirmPassword': 'Hide confirmation password',

    // Confirm email
    'confirmEmailTitle': 'Confirm your email',
    'confirmEmailDescription':
        "Is this the correct email address? We'll send a 6-digit verification code to this email.",
    'confirmEmailSendingOtp': 'Sending OTP...',
    'confirmEmailChange': 'Change email',
    'confirmEmailNoCode': 'No verification code has been sent yet.',
    'confirmEmailMissingDraft':
        'No registration details were found. Please return to the registration form to continue.',
    'confirmEmailBackToRegistration': 'Back to registration',
    'confirmEmailErrorSemantics': 'Registration error',

    // Verify email OTP
    'verifyEmailTitle': 'Verify your email',
    'verifyEmailNotVerifiedTo':
        "Your email isn't verified yet. Send a verification code to",
    'verifyEmailNotVerifiedRegistered':
        "Your email isn't verified yet. Send a verification code to your registered email.",
    'verifyEmailDeliveryFailed':
        "We couldn't send the verification code. Please try again later.",
    'verifyEmailCodeRequestedTo':
        'Verification code requested for {destination}.',
    'verifyEmailCodeRequestedRegistered':
        'Verification code requested for your registered email.',
    'verifyEmailCodeSentTo': 'Verification code sent to {destination}.',
    'verifyEmailCodeSentRegistered':
        'Verification code sent to your registered email.',
    'verifyEmailDeliveryUnconfirmed':
        "We couldn't confirm verification code delivery. Please try again.",
    'verifyEmailSending': 'Sending...',

    // Verify reset OTP
    'verifyResetTitle': 'Verify OTP',
    'verifyResetResendOtp': 'Resend OTP',
    'verifyResetResending': 'Resending...',
    'verifyResetChangeEmail': 'Change Email',
    'verifyResetDeliveryFailed':
        "We couldn't send the reset code. Please try again later.",
    'verifyResetRequested': 'Reset code requested for your registered email.',
    'verifyResetSent': 'Reset code sent to your registered email.',
    'verifyResetUnconfirmed':
        "We couldn't confirm reset code delivery. Please try again.",

    // Forgot password
    'forgotTitle': 'Forgot Password?',
    'forgotDescription':
        "Enter your registered email or mobile number and we'll send a verification code to your registered email address.",
    'forgotSending': 'Sending...',
    'forgotBackToSignIn': 'Back to Sign In',
    'forgotCooldownTitle': 'Resend Cooldown',
    'forgotCooldownBody':
        'A reset code has already been sent. You can resend another code after {time}.',
    'forgotCooldownBodyGeneric':
        'A reset code has already been sent. Please wait before requesting another.',
    'forgotUnknownError': 'Something went wrong. Please try again.',
    'forgotShortTime': 'a short time',
    'forgotNow': 'now',
    'forgotMinuteOne': '{count} minute',
    'forgotMinuteMany': '{count} minutes',

    // Set new password
    'setPasswordTitle': 'Set New Password',
    'setPasswordSubtitle':
        'Enter your new password below. The password must be at least 8 characters.',
    'setPasswordNewLabel': 'New Password',
    'setPasswordNewHint': 'Enter new password',
    'setPasswordEmpty': 'Please enter a password',
    'setPasswordConfirmLabel': 'Confirm Password',
    'setPasswordConfirmHint': 'Confirm new password',
    'setPasswordChange': 'Change Password',
    'setPasswordUpdating': 'Updating Password...',
    'setPasswordRemember': 'Remember your password?',
    'setPasswordBackToSignIn': 'Back to sign in',
    'setPasswordCountdown': 'Password reset session expires in {time}',
    'setPasswordExpired': 'Password reset session has expired.',
    'setPasswordExpiredMessage':
        'Password reset session has expired. Please restart the password reset process.',
    'setPasswordRestart': 'Restart password reset',
    'setPasswordFailed': 'Failed to reset password. Please try again.',

    // Password changed
    'passwordChangedTitle': 'Password Changed!',
    'passwordChangedMessage':
        'Your password has been successfully changed. You can now sign in with your new password.',
    'passwordChangedNotice':
        'A password change notification has been queued to your registered email address. You should receive it shortly.',
    'passwordChangedBack': 'Back to Sign In',
  },
  'te': {
    // Shared
    'authGoBack': 'వెనుకకు వెళ్లండి',
    'authErrorSemantics': 'ప్రామాణీకరణ లోపం',
    'authChipFarming': 'వ్యవసాయం',
    'authChipIntelligence': 'తెలివి',
    'authChipSimplicity': 'సరళత',
    'authShowPassword': 'పాస్‌వర్డ్ చూపించండి',
    'authHidePassword': 'పాస్‌వర్డ్ దాచండి',
    'authEmailSemantics': 'ఇమెయిల్ {email}',
    'authEmailAddress': 'ఇమెయిల్ చిరునామా',
    'authMobileNumber': 'మొబైల్ నంబర్',
    'authPassword': 'పాస్‌వర్డ్',
    'authFullName': 'పూర్తి పేరు',
    'authSignIn': 'సైన్ ఇన్',
    'authSigningIn': 'సైన్ ఇన్ అవుతోంది...',
    'authVerifyCode': 'కోడ్ ధృవీకరించండి',
    'authVerifying': 'ధృవీకరిస్తోంది...',
    'authSendOtp': 'OTP పంపండి',
    'authResendCode': 'కోడ్ మళ్లీ పంపండి',
    'authSendCode': 'కోడ్ పంపండి',
    'authBackToLogin': 'లాగిన్‌కు తిరిగి వెళ్లండి',
    'authEmailOrMobile': 'ఇమెయిల్ లేదా మొబైల్ నంబర్',
    'authIdentifierEmpty': 'దయచేసి మీ ఇమెయిల్ లేదా మొబైల్ నంబర్ నమోదు చేయండి',
    'authIdentifierInvalid':
        'సరైన ఇమెయిల్ లేదా 10 అంకెల మొబైల్ నంబర్ నమోదు చేయండి',
    'authPasswordMinLength': 'పాస్‌వర్డ్ కనీసం 8 అక్షరాలు ఉండాలి',
    'authConfirmPasswordEmpty': 'దయచేసి మీ పాస్‌వర్డ్ నిర్ధారించండి',
    'authPasswordEmpty': 'దయచేసి మీ పాస్‌వర్డ్ నమోదు చేయండి',
    'authPasswordsMismatch': 'పాస్‌వర్డ్‌లు సరిపోలలేదు',
    'authEnterCodeSentTo': 'పంపిన ధృవీకరణ కోడ్‌ను ఇక్కడ నమోదు చేయండి:',
    'authEnterCodeRegistered':
        'మీ నమోదిత ఇమెయిల్‌కు పంపిన ధృవీకరణ కోడ్‌ను నమోదు చేయండి.',
    'authResendIn': '00:{seconds} తర్వాత కోడ్ మళ్లీ పంపండి',
    'authDeliveryDisabled':
        'ఇమెయిల్ డెలివరీ ప్రస్తుతం అందుబాటులో లేదు. దయచేసి తర్వాత ప్రయత్నించండి.',
    'authWaitBeforeResend': 'మరో కోడ్ అడగడానికి ముందు కొంతసేపు వేచి ఉండండి.',
    'authPleaseWait': 'దయచేసి వేచి ఉండండి...',
    'authOk': 'సరే',

    // Splash
    'splashTagline': 'తెలివైన నిర్ణయాలు, ఆరోగ్యకరమైన పంటలు.',
    'splashBrandValues': 'వ్యవసాయం • తెలివి • సరళత',
    'splashRestoringSession': 'మీ సెషన్ పునరుద్ధరిస్తోంది',
    'splashWelcomeBack': 'తిరిగి స్వాగతం',
    'splashPreparing': 'మీ అనుభవాన్ని సిద్ధం చేస్తోంది',

    // Login
    'loginTitle': 'తిరిగి స్వాగతం',
    'loginSubtitle': 'మీ పొలాన్ని చూసుకోవడం కొనసాగించడానికి సైన్ ఇన్ చేయండి.',
    'loginIdentifierHint': 'మీ ఇమెయిల్ లేదా మొబైల్ నమోదు చేయండి',
    'loginPasswordHint': 'మీ పాస్‌వర్డ్ నమోదు చేయండి',
    'loginForgotPassword': 'పాస్‌వర్డ్ మర్చిపోయారా?',
    'loginNoAccount': 'FarmMate కి కొత్తవారా?',
    'loginErrorSemantics': 'లాగిన్ లోపం',

    // Register
    'registerTitle': 'మీ ఖాతాను సృష్టించండి',
    'registerSubtitle':
        'మీ వ్యవసాయ అనుభవాన్ని వ్యక్తిగతీకరించడానికి కొన్ని వివరాలు.',
    'registerSectionDetails': 'మీ వివరాలు',
    'registerSectionSecurity': 'మీ ఖాతాను సురక్షితం చేయండి',
    'registerFullNameHint': 'మీ పూర్తి పేరు నమోదు చేయండి',
    'registerFullNameShort': 'పూర్తి పేరు కనీసం 3 అక్షరాలు ఉండాలి',
    'registerMobileHint': '10 అంకెల మొబైల్ నంబర్',
    'registerMobileInvalid': 'మొబైల్ నంబర్ సరిగ్గా 10 అంకెలు ఉండాలి',
    'registerEmailHint': 'name@example.com',
    'registerEmailEmpty': 'దయచేసి మీ ఇమెయిల్ చిరునామా నమోదు చేయండి',
    'registerEmailInvalid': 'దయచేసి సరైన ఇమెయిల్ చిరునామా నమోదు చేయండి',
    'registerPasswordHint': 'కనీసం 8 అక్షరాలు',
    'registerConfirmLabel': 'పాస్‌వర్డ్ నిర్ధారించండి',
    'registerConfirmHint': 'మీ పాస్‌వర్డ్ మళ్లీ నమోదు చేయండి',
    'registerCreateAccount': 'ఖాతా సృష్టించండి',
    'registerCreatingAccount': 'ఖాతా సృష్టిస్తోంది...',
    'registerErrorSemantics': 'నమోదు లోపం',
    'registerPasswordStrength': 'పాస్‌వర్డ్ బలం',
    'registerStrengthSemantics': 'పాస్‌వర్డ్ బలం: {strength}',
    'registerStrengthWeak': 'బలహీనం',
    'registerStrengthGood': 'మంచిది',
    'registerStrengthStrong': 'బలమైనది',
    'registerPasswordsMatch': 'పాస్‌వర్డ్‌లు సరిపోలాయి',
    'registerHaveAccount': 'ఇప్పటికే ఖాతా ఉందా?',
    'registerShowConfirmPassword': 'నిర్ధారణ పాస్‌వర్డ్ చూపించండి',
    'registerHideConfirmPassword': 'నిర్ధారణ పాస్‌వర్డ్ దాచండి',

    // Confirm email
    'confirmEmailTitle': 'మీ ఇమెయిల్ నిర్ధారించండి',
    'confirmEmailDescription':
        'ఇది సరైన ఇమెయిల్ చిరునామా? ఈ ఇమెయిల్‌కు 6 అంకెల ధృవీకరణ కోడ్ పంపుతాము.',
    'confirmEmailSendingOtp': 'OTP పంపుతోంది...',
    'confirmEmailChange': 'ఇమెయిల్ మార్చండి',
    'confirmEmailNoCode': 'ఇంకా ధృవీకరణ కోడ్ పంపలేదు.',
    'confirmEmailMissingDraft':
        'నమోదు వివరాలు కనబడలేదు. కొనసాగించడానికి నమోదు ఫారంకు తిరిగి వెళ్లండి.',
    'confirmEmailBackToRegistration': 'నమోదుకు తిరిగి వెళ్లండి',
    'confirmEmailErrorSemantics': 'నమోదు లోపం',

    // Verify email OTP
    'verifyEmailTitle': 'మీ ఇమెయిల్ ధృవీకరించండి',
    'verifyEmailNotVerifiedTo':
        'మీ ఇమెయిల్ ఇంకా ధృవీకరించబడలేదు. ధృవీకరణ కోడ్ పంపండి:',
    'verifyEmailNotVerifiedRegistered':
        'మీ ఇమెయిల్ ఇంకా ధృవీకరించబడలేదు. మీ నమోదిత ఇమెయిల్‌కు ధృవీకరణ కోడ్ పంపండి.',
    'verifyEmailDeliveryFailed':
        'ధృవీకరణ కోడ్ పంపలేకపోయాము. దయచేసి తర్వాత ప్రయత్నించండి.',
    'verifyEmailCodeRequestedTo':
        '{destination} కోసం ధృవీకరణ కోడ్ అభ్యర్థించబడింది.',
    'verifyEmailCodeRequestedRegistered':
        'మీ నమోదిత ఇమెయిల్ కోసం ధృవీకరణ కోడ్ అభ్యర్థించబడింది.',
    'verifyEmailCodeSentTo': '{destination} కు ధృవీకరణ కోడ్ పంపబడింది.',
    'verifyEmailCodeSentRegistered':
        'మీ నమోదిత ఇమెయిల్‌కు ధృవీకరణ కోడ్ పంపబడింది.',
    'verifyEmailDeliveryUnconfirmed':
        'ధృవీకరణ కోడ్ డెలివరీ నిర్ధారించలేకపోయాము. దయచేసి మళ్లీ ప్రయత్నించండి.',
    'verifyEmailSending': 'పంపుతోంది...',

    // Verify reset OTP
    'verifyResetTitle': 'OTP ధృవీకరించండి',
    'verifyResetResendOtp': 'OTP మళ్లీ పంపండి',
    'verifyResetResending': 'మళ్లీ పంపుతోంది...',
    'verifyResetChangeEmail': 'ఇమెయిల్ మార్చండి',
    'verifyResetDeliveryFailed':
        'రీసెట్ కోడ్ పంపలేకపోయాము. దయచేసి తర్వాత ప్రయత్నించండి.',
    'verifyResetRequested':
        'మీ నమోదిత ఇమెయిల్ కోసం రీసెట్ కోడ్ అభ్యర్థించబడింది.',
    'verifyResetSent': 'మీ నమోదిత ఇమెయిల్‌కు రీసెట్ కోడ్ పంపబడింది.',
    'verifyResetUnconfirmed':
        'రీసెట్ కోడ్ డెలివరీ నిర్ధారించలేకపోయాము. దయచేసి మళ్లీ ప్రయత్నించండి.',

    // Forgot password
    'forgotTitle': 'పాస్‌వర్డ్ మర్చిపోయారా?',
    'forgotDescription':
        'మీ నమోదిత ఇమెయిల్ లేదా మొబైల్ నంబర్ నమోదు చేయండి. మీ నమోదిత ఇమెయిల్ చిరునామాకు ధృవీకరణ కోడ్ పంపుతాము.',
    'forgotSending': 'పంపుతోంది...',
    'forgotBackToSignIn': 'సైన్ ఇన్‌కు తిరిగి వెళ్లండి',
    'forgotCooldownTitle': 'మళ్లీ పంపే సమయం',
    'forgotCooldownBody':
        'రీసెట్ కోడ్ ఇప్పటికే పంపబడింది. {time} తర్వాత మళ్లీ పంపవచ్చు.',
    'forgotCooldownBodyGeneric':
        'రీసెట్ కోడ్ ఇప్పటికే పంపబడింది. మరోసారి అడగడానికి ముందు వేచి ఉండండి.',
    'forgotUnknownError': 'ఏదో తప్పు జరిగింది. దయచేసి మళ్లీ ప్రయత్నించండి.',
    'forgotShortTime': 'కొద్దిసేపటి',
    'forgotNow': 'ఇప్పుడే',
    'forgotMinuteOne': '{count} నిమిషం',
    'forgotMinuteMany': '{count} నిమిషాలు',

    // Set new password
    'setPasswordTitle': 'కొత్త పాస్‌వర్డ్ సెట్ చేయండి',
    'setPasswordSubtitle':
        'మీ కొత్త పాస్‌వర్డ్ క్రింద నమోదు చేయండి. పాస్‌వర్డ్ కనీసం 8 అక్షరాలు ఉండాలి.',
    'setPasswordNewLabel': 'కొత్త పాస్‌వర్డ్',
    'setPasswordNewHint': 'కొత్త పాస్‌వర్డ్ నమోదు చేయండి',
    'setPasswordEmpty': 'దయచేసి పాస్‌వర్డ్ నమోదు చేయండి',
    'setPasswordConfirmLabel': 'పాస్‌వర్డ్ నిర్ధారించండి',
    'setPasswordConfirmHint': 'కొత్త పాస్‌వర్డ్ నిర్ధారించండి',
    'setPasswordChange': 'పాస్‌వర్డ్ మార్చండి',
    'setPasswordUpdating': 'పాస్‌వర్డ్ అప్‌డేట్ అవుతోంది...',
    'setPasswordRemember': 'మీ పాస్‌వర్డ్ గుర్తుందా?',
    'setPasswordBackToSignIn': 'సైన్ ఇన్‌కు తిరిగి వెళ్లండి',
    'setPasswordCountdown': 'పాస్‌వర్డ్ రీసెట్ సెషన్ {time}లో ముగుస్తుంది',
    'setPasswordExpired': 'పాస్‌వర్డ్ రీసెట్ సెషన్ ముగిసింది.',
    'setPasswordExpiredMessage':
        'పాస్‌వర్డ్ రీసెట్ సెషన్ ముగిసింది. దయచేసి రీసెట్ ప్రక్రియను మళ్లీ ప్రారంభించండి.',
    'setPasswordRestart': 'పాస్‌వర్డ్ రీసెట్ మళ్లీ ప్రారంభించండి',
    'setPasswordFailed':
        'పాస్‌వర్డ్ రీసెట్ చేయలేకపోయాము. దయచేసి మళ్లీ ప్రయత్నించండి.',

    // Password changed
    'passwordChangedTitle': 'పాస్‌వర్డ్ మార్చబడింది!',
    'passwordChangedMessage':
        'మీ పాస్‌వర్డ్ విజయవంతంగా మార్చబడింది. ఇప్పుడు కొత్త పాస్‌వర్డ్‌తో సైన్ ఇన్ చేయవచ్చు.',
    'passwordChangedNotice':
        'మీ నమోదిత ఇమెయిల్ చిరునామాకు పాస్‌వర్డ్ మార్పు నోటిఫికేషన్ క్యూలో ఉంచబడింది. త్వరలో అందుతుంది.',
    'passwordChangedBack': 'సైన్ ఇన్‌కు తిరిగి వెళ్లండి',
  },
  'hi': {
    // Shared
    'authGoBack': 'वापस जाएँ',
    'authErrorSemantics': 'प्रमाणीकरण त्रुटि',
    'authChipFarming': 'खेती',
    'authChipIntelligence': 'बुद्धिमत्ता',
    'authChipSimplicity': 'सरलता',
    'authShowPassword': 'पासवर्ड दिखाएँ',
    'authHidePassword': 'पासवर्ड छिपाएँ',
    'authEmailSemantics': 'ईमेल {email}',
    'authEmailAddress': 'ईमेल पता',
    'authMobileNumber': 'मोबाइल नंबर',
    'authPassword': 'पासवर्ड',
    'authFullName': 'पूरा नाम',
    'authSignIn': 'साइन इन',
    'authSigningIn': 'साइन इन हो रहा है...',
    'authVerifyCode': 'कोड सत्यापित करें',
    'authVerifying': 'सत्यापन हो रहा है...',
    'authSendOtp': 'OTP भेजें',
    'authResendCode': 'कोड फिर भेजें',
    'authSendCode': 'कोड भेजें',
    'authBackToLogin': 'लॉगिन पर वापस जाएँ',
    'authEmailOrMobile': 'ईमेल या मोबाइल नंबर',
    'authIdentifierEmpty': 'कृपया अपना ईमेल या मोबाइल नंबर दर्ज करें',
    'authIdentifierInvalid': 'मान्य ईमेल या 10 अंकों का मोबाइल नंबर दर्ज करें',
    'authPasswordMinLength': 'पासवर्ड कम से कम 8 अक्षरों का होना चाहिए',
    'authConfirmPasswordEmpty': 'कृपया अपने पासवर्ड की पुष्टि करें',
    'authPasswordEmpty': 'कृपया अपना पासवर्ड दर्ज करें',
    'authPasswordsMismatch': 'पासवर्ड मेल नहीं खाते',
    'authEnterCodeSentTo': 'भेजा गया सत्यापन कोड यहाँ दर्ज करें:',
    'authEnterCodeRegistered':
        'अपने पंजीकृत ईमेल पर भेजा गया सत्यापन कोड दर्ज करें।',
    'authResendIn': '00:{seconds} बाद कोड फिर भेजें',
    'authDeliveryDisabled':
        'ईमेल डिलीवरी अभी उपलब्ध नहीं है। कृपया बाद में पुनः प्रयास करें।',
    'authWaitBeforeResend': 'दूसरा कोड माँगने से पहले कृपया प्रतीक्षा करें।',
    'authPleaseWait': 'कृपया प्रतीक्षा करें...',
    'authOk': 'ठीक है',

    // Splash
    'splashTagline': 'स्मार्ट निर्णय, स्वस्थ फसल।',
    'splashBrandValues': 'खेती • बुद्धिमत्ता • सरलता',
    'splashRestoringSession': 'आपका सत्र बहाल हो रहा है',
    'splashWelcomeBack': 'वापसी पर स्वागत है',
    'splashPreparing': 'आपका अनुभव तैयार हो रहा है',

    // Login
    'loginTitle': 'वापसी पर स्वागत है',
    'loginSubtitle': 'अपने खेत की देखभाल जारी रखने के लिए साइन इन करें।',
    'loginIdentifierHint': 'अपना ईमेल या मोबाइल दर्ज करें',
    'loginPasswordHint': 'अपना पासवर्ड दर्ज करें',
    'loginForgotPassword': 'पासवर्ड भूल गए?',
    'loginNoAccount': 'FarmMate पर नए हैं?',
    'loginErrorSemantics': 'लॉगिन त्रुटि',

    // Register
    'registerTitle': 'अपना खाता बनाएँ',
    'registerSubtitle': 'आपके खेती अनुभव को व्यक्तिगत बनाने के लिए कुछ विवरण।',
    'registerSectionDetails': 'आपका विवरण',
    'registerSectionSecurity': 'अपना खाता सुरक्षित करें',
    'registerFullNameHint': 'अपना पूरा नाम दर्ज करें',
    'registerFullNameShort': 'पूरा नाम कम से कम 3 अक्षरों का होना चाहिए',
    'registerMobileHint': '10 अंकों का मोबाइल नंबर',
    'registerMobileInvalid': 'मोबाइल नंबर ठीक 10 अंकों का होना चाहिए',
    'registerEmailHint': 'name@example.com',
    'registerEmailEmpty': 'कृपया अपना ईमेल पता दर्ज करें',
    'registerEmailInvalid': 'कृपया मान्य ईमेल पता दर्ज करें',
    'registerPasswordHint': 'कम से कम 8 अक्षर',
    'registerConfirmLabel': 'पासवर्ड की पुष्टि करें',
    'registerConfirmHint': 'अपना पासवर्ड फिर से दर्ज करें',
    'registerCreateAccount': 'खाता बनाएँ',
    'registerCreatingAccount': 'खाता बन रहा है...',
    'registerErrorSemantics': 'पंजीकरण त्रुटि',
    'registerPasswordStrength': 'पासवर्ड की मज़बूती',
    'registerStrengthSemantics': 'पासवर्ड की मज़बूती: {strength}',
    'registerStrengthWeak': 'कमज़ोर',
    'registerStrengthGood': 'अच्छा',
    'registerStrengthStrong': 'मज़बूत',
    'registerPasswordsMatch': 'पासवर्ड मेल खाते हैं',
    'registerHaveAccount': 'पहले से खाता है?',
    'registerShowConfirmPassword': 'पुष्टि पासवर्ड दिखाएँ',
    'registerHideConfirmPassword': 'पुष्टि पासवर्ड छिपाएँ',

    // Confirm email
    'confirmEmailTitle': 'अपना ईमेल पुष्टि करें',
    'confirmEmailDescription':
        'क्या यह सही ईमेल पता है? हम इस ईमेल पर 6 अंकों का सत्यापन कोड भेजेंगे।',
    'confirmEmailSendingOtp': 'OTP भेजा जा रहा है...',
    'confirmEmailChange': 'ईमेल बदलें',
    'confirmEmailNoCode': 'अभी तक कोई सत्यापन कोड नहीं भेजा गया।',
    'confirmEmailMissingDraft':
        'पंजीकरण विवरण नहीं मिला। जारी रखने के लिए पंजीकरण फ़ॉर्म पर लौटें।',
    'confirmEmailBackToRegistration': 'पंजीकरण पर वापस जाएँ',
    'confirmEmailErrorSemantics': 'पंजीकरण त्रुटि',

    // Verify email OTP
    'verifyEmailTitle': 'अपना ईमेल सत्यापित करें',
    'verifyEmailNotVerifiedTo':
        'आपका ईमेल अभी सत्यापित नहीं है। सत्यापन कोड भेजें:',
    'verifyEmailNotVerifiedRegistered':
        'आपका ईमेल अभी सत्यापित नहीं है। अपने पंजीकृत ईमेल पर सत्यापन कोड भेजें।',
    'verifyEmailDeliveryFailed':
        'सत्यापन कोड नहीं भेज सके। कृपया बाद में पुनः प्रयास करें।',
    'verifyEmailCodeRequestedTo':
        '{destination} के लिए सत्यापन कोड का अनुरोध किया गया।',
    'verifyEmailCodeRequestedRegistered':
        'आपके पंजीकृत ईमेल के लिए सत्यापन कोड का अनुरोध किया गया।',
    'verifyEmailCodeSentTo': '{destination} पर सत्यापन कोड भेजा गया।',
    'verifyEmailCodeSentRegistered':
        'आपके पंजीकृत ईमेल पर सत्यापन कोड भेजा गया।',
    'verifyEmailDeliveryUnconfirmed':
        'सत्यापन कोड की डिलीवरी की पुष्टि नहीं कर सके। कृपया पुनः प्रयास करें।',
    'verifyEmailSending': 'भेजा जा रहा है...',

    // Verify reset OTP
    'verifyResetTitle': 'OTP सत्यापित करें',
    'verifyResetResendOtp': 'OTP फिर भेजें',
    'verifyResetResending': 'फिर भेजा जा रहा है...',
    'verifyResetChangeEmail': 'ईमेल बदलें',
    'verifyResetDeliveryFailed':
        'रीसेट कोड नहीं भेज सके। कृपया बाद में पुनः प्रयास करें।',
    'verifyResetRequested':
        'आपके पंजीकृत ईमेल के लिए रीसेट कोड का अनुरोध किया गया।',
    'verifyResetSent': 'आपके पंजीकृत ईमेल पर रीसेट कोड भेजा गया।',
    'verifyResetUnconfirmed':
        'रीसेट कोड की डिलीवरी की पुष्टि नहीं कर सके। कृपया पुनः प्रयास करें।',

    // Forgot password
    'forgotTitle': 'पासवर्ड भूल गए?',
    'forgotDescription':
        'अपना पंजीकृत ईमेल या मोबाइल नंबर दर्ज करें, हम आपके पंजीकृत ईमेल पते पर सत्यापन कोड भेजेंगे।',
    'forgotSending': 'भेजा जा रहा है...',
    'forgotBackToSignIn': 'साइन इन पर वापस जाएँ',
    'forgotCooldownTitle': 'फिर भेजने की प्रतीक्षा',
    'forgotCooldownBody':
        'रीसेट कोड पहले ही भेजा जा चुका है। आप {time} बाद फिर भेज सकते हैं।',
    'forgotCooldownBodyGeneric':
        'रीसेट कोड पहले ही भेजा जा चुका है। कृपया दोबारा माँगने से पहले प्रतीक्षा करें।',
    'forgotUnknownError': 'कुछ गलत हो गया। कृपया पुनः प्रयास करें।',
    'forgotShortTime': 'थोड़ी देर',
    'forgotNow': 'अभी',
    'forgotMinuteOne': '{count} मिनट',
    'forgotMinuteMany': '{count} मिनट',

    // Set new password
    'setPasswordTitle': 'नया पासवर्ड सेट करें',
    'setPasswordSubtitle':
        'नीचे अपना नया पासवर्ड दर्ज करें। पासवर्ड कम से कम 8 अक्षरों का होना चाहिए।',
    'setPasswordNewLabel': 'नया पासवर्ड',
    'setPasswordNewHint': 'नया पासवर्ड दर्ज करें',
    'setPasswordEmpty': 'कृपया पासवर्ड दर्ज करें',
    'setPasswordConfirmLabel': 'पासवर्ड की पुष्टि करें',
    'setPasswordConfirmHint': 'नए पासवर्ड की पुष्टि करें',
    'setPasswordChange': 'पासवर्ड बदलें',
    'setPasswordUpdating': 'पासवर्ड अपडेट हो रहा है...',
    'setPasswordRemember': 'पासवर्ड याद है?',
    'setPasswordBackToSignIn': 'साइन इन पर वापस जाएँ',
    'setPasswordCountdown': 'पासवर्ड रीसेट सत्र {time} में समाप्त होगा',
    'setPasswordExpired': 'पासवर्ड रीसेट सत्र समाप्त हो गया है।',
    'setPasswordExpiredMessage':
        'पासवर्ड रीसेट सत्र समाप्त हो गया है। कृपया रीसेट प्रक्रिया फिर से शुरू करें।',
    'setPasswordRestart': 'पासवर्ड रीसेट फिर शुरू करें',
    'setPasswordFailed': 'पासवर्ड रीसेट नहीं हो सका। कृपया पुनः प्रयास करें।',

    // Password changed
    'passwordChangedTitle': 'पासवर्ड बदल गया!',
    'passwordChangedMessage':
        'आपका पासवर्ड सफलतापूर्वक बदल गया है। अब आप नए पासवर्ड से साइन इन कर सकते हैं।',
    'passwordChangedNotice':
        'आपके पंजीकृत ईमेल पते पर पासवर्ड बदलने की सूचना कतार में रखी गई है। आपको वह जल्द मिलेगी।',
    'passwordChangedBack': 'साइन इन पर वापस जाएँ',
  },
};

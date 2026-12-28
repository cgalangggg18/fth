/// The server still says "Strike" where the app says "Violation". Texts it
/// writes itself (notifications, error messages, what to do next) go through
/// here, so users read one word. Remove this once the backend says
/// "Violation" too. The API's own names (`strikes/`, `strike_id`) stay.
String inAppWords(String text) => text
    .replaceAll('Strikes', 'Violations')
    .replaceAll('Strike', 'Violation')
    .replaceAll('strikes', 'violations')
    .replaceAll('strike', 'violation');

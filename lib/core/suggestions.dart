/// Ready-made choices, so most things can be picked instead of typed.
/// Every list is only a starting point: the user can always type something else.
library;

/// Options matching [query], best first. Each typed word must start a word of the option.
List<String> matchOptions(Iterable<String> options, String query) {
  final q = query.trim().toLowerCase();
  final all = options.toSet().toList();
  // Nothing typed, or a finished choice: show the whole list to switch to another.
  if (q.isEmpty || all.any((o) => o.toLowerCase() == q)) return all;
  final words = q.split(RegExp(r'\s+'));
  bool matches(String option) {
    final o = option.toLowerCase();
    final parts = o.split(RegExp(r'[\s/(),:.-]+'));
    return o.contains(q) || words.every((w) => parts.any((p) => p.startsWith(w)));
  }

  final hits = all.where(matches).toList();
  return [
    ...hits.where((o) => o.toLowerCase().startsWith(q)),
    ...hits.where((o) => !o.toLowerCase().startsWith(q)),
  ];
}

const popularTopics = ['System design basics', 'JavaScript', 'SQL', 'Personal finance', 'Psychology', 'World history'];

const learningTopics = [
  ...popularTopics,
  'Algorithms', 'Android development', 'Angular', 'API design', 'Artificial intelligence', 'Astronomy', 'AWS',
  'Behavioural economics', 'Big O notation', 'Biology', 'Blockchain', 'Business strategy', 'C++', 'Chemistry',
  'Climate science', 'Communication skills', 'Computer networks', 'Critical thinking', 'CSS', 'Cybersecurity',
  'Data structures', 'Databases', 'Deep learning', 'Design patterns', 'DevOps', 'Distributed systems', 'Django',
  'Docker', 'Economics', 'English grammar', 'English vocabulary', 'Entrepreneurship', 'Express.js', 'Flutter and Dart',
  'French', 'Geography', 'German', 'Git', 'Go', 'GraphQL', 'Health and nutrition', 'Hindi', 'HTML', 'Indian history',
  'Indian polity', 'Investing', 'Japanese', 'Java', 'Kotlin', 'Kubernetes', 'Leadership', 'Linux', 'Logic puzzles',
  'Machine learning', 'Marketing', 'Microservices', 'MongoDB', 'Negotiation', 'Next.js', 'Node.js',
  'Operating systems', 'Philosophy', 'Physics', 'PostgreSQL', 'Probability', 'Product management', 'Prompt engineering',
  'Public speaking', 'Python', 'React', 'React Native', 'Redis', 'Rust', 'Science facts', 'Software architecture',
  'Software testing', 'Spanish', 'Spring Boot', 'Statistics', 'Stock market basics', 'Swift', 'Technical analysis',
  'Time management', 'TypeScript', 'UI and UX design', 'Vue.js', 'Web performance', 'Web security',
];

const codeTopics = [
  'Array methods', 'Async and await', 'CSS layout', 'Dart and Flutter', 'Error handling', 'Express middleware',
  'Go concurrency', 'Hoisting and scope', 'Java collections', 'MongoDB queries', 'Node.js streams', 'Python basics',
  'Python decorators and generators', 'React hooks', 'React rendering', 'Recursion', 'Regular expressions',
  'REST API design', 'Rust ownership', 'Sorting and searching', 'SQL indexes and transactions', 'SQL joins',
  'Type coercion', 'Web security bugs',
];

const jobRoles = [
  'Software engineer', 'Frontend engineer', 'Backend engineer', 'Full-stack engineer', 'Node.js developer',
  'React developer', 'Flutter developer', 'Android developer', 'iOS developer', 'Java developer', 'Python developer',
  'AI engineer', 'Business analyst', 'Cloud engineer', 'Customer success manager', 'Data analyst', 'Data engineer',
  'Data scientist', 'Database administrator', 'DevOps engineer', 'Digital marketing manager', 'Embedded engineer',
  'Engineering manager', 'Financial analyst', 'Game developer', 'Graphic designer', 'HR manager',
  'Machine learning engineer', 'Operations manager', 'Product designer', 'Product manager', 'Project manager',
  'QA engineer', 'Sales executive', 'Security engineer', 'Site reliability engineer', 'Solutions architect',
  'Technical writer', 'UX designer',
];

const companies = [
  'Accenture', 'Adobe', 'Airbnb', 'Amazon', 'Apple', 'Atlassian', 'Capgemini', 'Cisco', 'Cognizant', 'CRED', 'Deloitte',
  'Flipkart', 'Goldman Sachs', 'Google', 'HCLTech', 'IBM', 'Infosys', 'Intel', 'JPMorgan Chase', 'LinkedIn', 'Meesho',
  'Meta', 'Microsoft', 'Netflix', 'NVIDIA', 'Oracle', 'Paytm', 'PhonePe', 'Razorpay', 'Salesforce', 'Samsung', 'SAP',
  'Spotify', 'Startup', 'Stripe', 'Swiggy', 'Tata Consultancy Services', 'Tech Mahindra', 'Tesla', 'Uber', 'Walmart',
  'Wipro', 'Zerodha', 'Zoho', 'Zomato',
];

const reminders = [
  'Drink water', 'Take a walk', 'Stretch', 'Rest your eyes', 'Take medicine', 'Exercise', 'Meditate', 'Study time',
  'Review flashcards', 'Read a book', 'Practise coding', 'Plan tomorrow', 'Write in your journal', 'Go to bed',
  'Wake up', 'Eat lunch', 'Eat dinner', 'Call family', 'Pay bills', 'Log work hours', 'Stand-up meeting',
  'Check email', 'Buy groceries', 'Water the plants',
];

const aiTasks = [
  'Top technology news today',
  'Top world news today',
  'Latest AI news and releases',
  'Weather today and what to wear',
  'One useful programming tip',
  'A new English word with an example',
  'A motivating thought for my current goal',
  'Cricket scores and results',
  'Football scores and results',
  'New software engineering job openings for me',
  'A healthy meal idea',
  'Important events this week in my city',
];

const markets = [
  'Indian market: Nifty 50, Sensex and Bank Nifty',
  'US market: S&P 500, Nasdaq and Dow',
  'My stocks',
  'Crypto: Bitcoin and Ethereum',
  'Gold, silver and crude oil',
];

const pageChanges = [
  'Any important change', 'Price drops', 'Back in stock', 'New job postings', 'Results announced', 'New articles',
  'Date or deadline changes',
];

/// Shown as "Name (EXCHANGE:SYMBOL)", in Google Finance form.
const stocks = [
  'Reliance Industries (NSE:RELIANCE)', 'Tata Consultancy Services (NSE:TCS)', 'HDFC Bank (NSE:HDFCBANK)',
  'Infosys (NSE:INFY)', 'ICICI Bank (NSE:ICICIBANK)', 'State Bank of India (NSE:SBIN)',
  'Bharti Airtel (NSE:BHARTIARTL)', 'ITC (NSE:ITC)', 'Larsen & Toubro (NSE:LT)', 'Hindustan Unilever (NSE:HINDUNILVR)',
  'Axis Bank (NSE:AXISBANK)', 'Kotak Mahindra Bank (NSE:KOTAKBANK)', 'Bajaj Finance (NSE:BAJFINANCE)',
  'Maruti Suzuki (NSE:MARUTI)', 'Sun Pharma (NSE:SUNPHARMA)', 'Titan (NSE:TITAN)', 'Wipro (NSE:WIPRO)',
  'HCLTech (NSE:HCLTECH)', 'Asian Paints (NSE:ASIANPAINT)', 'NTPC (NSE:NTPC)', 'ONGC (NSE:ONGC)',
  'Adani Enterprises (NSE:ADANIENT)', 'Tata Steel (NSE:TATASTEEL)', 'Apple (NASDAQ:AAPL)', 'Microsoft (NASDAQ:MSFT)',
  'Alphabet (NASDAQ:GOOGL)', 'Amazon (NASDAQ:AMZN)', 'NVIDIA (NASDAQ:NVDA)', 'Meta (NASDAQ:META)',
  'Tesla (NASDAQ:TSLA)', 'Netflix (NASDAQ:NFLX)', 'AMD (NASDAQ:AMD)',
];

/// "Apple (NASDAQ:AAPL)" → "NASDAQ:AAPL". Anything typed by hand is taken as the symbol.
String stockSymbol(String option) =>
    (RegExp(r'\(([^)]+)\)$').firstMatch(option.trim())?.group(1) ?? option.trim()).toUpperCase();

/// "Apple (NASDAQ:AAPL)" → "Apple stock", for news search.
String stockQuery(String option) {
  final name = option.trim().replaceFirst(RegExp(r'\s*\([^)]+\)$'), '');
  return name == option.trim() ? name : '$name stock';
}

/// Facts to pick from in Memory, by category.
const memoryFacts = {
  'profile': [
    'User is a student', 'User is a working professional', 'User is a freelancer', 'User is looking for a job',
    'User lives in India',
  ],
  'preference': [
    'User prefers short answers', 'User prefers detailed explanations', 'User likes learning through examples',
    'User prefers simple English', 'User prefers replies in Hindi', 'User does not want notifications after 22:00',
  ],
  'goal': [
    'User is preparing for software engineering interviews', 'User wants to get a new job', 'User wants to learn to code',
    'User wants to improve their English', 'User wants to get fit', 'User wants to save more money',
    'User wants to read more books', 'User is preparing for an exam', 'User wants to start a business',
  ],
  'routine': [
    'User wakes up at 6:00', 'User wakes up at 7:00', 'User wakes up at 8:00', 'User goes to bed at 22:00',
    'User goes to bed at 23:00', 'User goes to bed at midnight', 'User works 9:00 to 18:00 on weekdays',
    'User works 10:00 to 19:00 on weekdays', 'User studies in the morning', 'User studies in the evening',
  ],
  'person': ['User lives with family', 'User lives alone', 'User is married', 'User has children'],
  'work': [
    'User is a software engineer', 'User is a frontend engineer', 'User is a backend engineer',
    'User is a full-stack engineer', 'User is a designer', 'User is a manager', 'User works from home',
    'User works in an office',
  ],
  'health': [
    'User is vegetarian', 'User is vegan', 'User goes to the gym', 'User walks every day',
    'User sits at a desk most of the day', 'User wants to sleep better',
  ],
  'finance': [
    'User invests in Indian stocks', 'User invests in US stocks', 'User invests in mutual funds',
    'User is new to investing', 'User tracks a monthly budget',
  ],
  'learning': [
    'User is learning JavaScript', 'User is learning Python', 'User is learning system design',
    'User is learning data structures and algorithms', 'User learns best with short daily sessions',
    'User is a beginner at programming',
  ],
};

const chatStarters = [
  'What should I learn next?', 'Teach me something new', 'How is my learning going?', 'Plan my day',
  'What can you do?', 'What do you know about me?', 'Show my schedules', 'Latest technology news',
  'Latest stock market news', "What's on my calendar today?", 'Summarise my unread emails', 'Show my open tasks',
  'Remind me to drink water every 2 hours', 'Send me a daily briefing at 8:00', 'Help me set a goal',
];

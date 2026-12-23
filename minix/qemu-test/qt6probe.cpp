// qt6probe: on-target runtime checks for the pkgsrc qt6-qtbase package.
// Usage: qt6probe core|net|sql|dbus|gui|widgets|wayland [seconds]
// Prints "CHECK <name> PASS|FAIL <detail>" lines; exit status = failures.
// No Q_OBJECT, so no moc step is needed to build it.
#include <QtCore>
#include <QtGui>
#include <QtWidgets>
#include <QtNetwork>
#include <QtSql>
#include <QtDBus>
#include <cstdio>

static int failures = 0;

static void check(const char *name, bool ok, const QString &detail = QString())
{
	std::printf("CHECK %-22s %s %s\n", name, ok ? "PASS" : "FAIL",
	    qPrintable(detail));
	std::fflush(stdout);
	if (!ok)
		failures++;
}

static void core()
{
	check("version", QString::fromLatin1(qVersion()) == QLatin1String("6.11.2"),
	    QString::fromLatin1(qVersion()) + QLatin1Char(' ') +
	    QSysInfo::kernelType() + QLatin1Char(' ') + QSysInfo::currentCpuArchitecture());
	check("dispatcher", true,
	    QString::fromLatin1(QAbstractEventDispatcher::instance()->metaObject()->className()));

	QRegularExpression re(QStringLiteral("^(\\w+)-(\\d+)\\.(\\d+)$"));
	auto m = re.match(QStringLiteral("qt-6.11"));
	check("regex-pcre2", m.hasMatch() && m.captured(3) == QLatin1String("11"), m.captured(0));

	QString s = QString::fromUtf8("Stra\xc3\x9f" "e");
	QLocale de(QLocale::German, QLocale::Germany);
	check("icu-upper", de.toUpper(s) == QString::fromUtf8("STRASSE"), de.toUpper(s));
	QCollator col(de);
	check("icu-collate", col.compare(QString::fromUtf8("\xc3\xa4"), QStringLiteral("b")) < 0,
	    QStringLiteral("a-umlaut < b"));
	check("locale-num", de.toString(1234567.5, 'f', 1) == QString::fromUtf8("1.234.567,5"),
	    de.toString(1234567.5, 'f', 1));
	QTimeZone tz("Europe/Madrid");
	check("timezone", tz.isValid(), tz.isValid() ? tz.displayName(QTimeZone::StandardTime) : QStringLiteral("invalid (no tzdata?)"));

	QByteArray big(1 << 20, 'x');
	check("zlib", qUncompress(qCompress(big)) == big, QString::number(qCompress(big).size()) + QStringLiteral(" bytes"));
	check("sha256", QCryptographicHash::hash("ixolo", QCryptographicHash::Sha256).toHex() == "29c9520c45acd1b23be17761c830d48300d47ac46a3b7babfff9950674e68b6c",
	    QString::fromLatin1(QCryptographicHash::hash("ixolo", QCryptographicHash::Sha256).toHex().left(16)));
	auto j = QJsonDocument::fromJson("{\"a\":[1,2,{\"b\":true}]}");
	check("json", j["a"][2]["b"].toBool(), QString::fromUtf8(j.toJson(QJsonDocument::Compact)));
	check("uuid", !QUuid::createUuid().isNull(), QUuid::createUuid().toString());
	check("random", QRandomGenerator::system()->generate() != QRandomGenerator::system()->generate());

	QTemporaryDir td;
	QSaveFile sf(td.filePath(QStringLiteral("f.txt")));
	sf.open(QIODevice::WriteOnly);
	sf.write("hello\n");
	bool saved = sf.commit();
	QFile f(td.filePath(QStringLiteral("f.txt")));
	check("file-io", saved && f.open(QIODevice::ReadOnly) && f.readAll() == "hello\n", td.path());
	QFileSystemWatcher w;
	check("fswatcher", w.addPath(td.path()), QStringLiteral("watch tmp dir"));
	QStorageInfo si(QStringLiteral("/"));
	check("storageinfo", si.isValid(), si.fileSystemType() + QLatin1Char(' ') + QString::number(si.bytesTotal() >> 20) + QStringLiteral(" MB"));

	{
		QProcess p;
		p.start(QStringLiteral("/bin/echo"), {QStringLiteral("from-child")});
		bool started = p.waitForStarted(10000);
		bool pok = p.waitForFinished(10000);
		QByteArray o = p.readAllStandardOutput(), e = p.readAllStandardError();
		check("qprocess-wait", started && pok && o == "from-child\n" && p.exitCode() == 0,
		    QStringLiteral("started=%1 finished=%2 exit=%3 status=%4 err=%5 out=[%6] stderr=[%7]")
		    .arg(started).arg(pok).arg(p.exitCode()).arg(p.exitStatus()).arg(p.error())
		    .arg(QString::fromLocal8Bit(o.toHex())).arg(QString::fromLocal8Bit(e)));
	}
	{
		// Same through the event loop (signals instead of waitFor*).
		QProcess p;
		QEventLoop l;
		QByteArray o;
		QObject::connect(&p, &QProcess::readyReadStandardOutput, [&] { o += p.readAllStandardOutput(); });
		QObject::connect(&p, &QProcess::finished, &l, &QEventLoop::quit);
		QTimer::singleShot(10000, &l, [&] { l.exit(1); });
		p.start(QStringLiteral("/bin/sh"), {QStringLiteral("-c"), QStringLiteral("echo out; echo err >&2; exit 3")});
		int lr = l.exec();
		o += p.readAllStandardOutput();
		QByteArray e = p.readAllStandardError();
		check("qprocess-loop", lr == 0 && o == "out\n" && e == "err\n" && p.exitCode() == 3,
		    QStringLiteral("loop=%1 exit=%2 out=[%3] err=[%4]").arg(lr).arg(p.exitCode())
		    .arg(QString::fromLocal8Bit(o.toHex())).arg(QString::fromLocal8Bit(e.toHex())));
	}
	{
		QProcess p;
		p.start(QStringLiteral("/bin/cat"));
		p.waitForStarted(10000);
		p.write("roundtrip\n");
		p.closeWriteChannel();
		bool pok = p.waitForFinished(10000);
		QByteArray o = p.readAllStandardOutput();
		check("qprocess-stdin", pok && o == "roundtrip\n", QStringLiteral("out=[%1]").arg(QString::fromLocal8Bit(o.toHex())));
	}

	// Cross-thread queued call and timers in an event loop.
	QThread t;
	t.start();
	QObject worker;
	worker.moveToThread(&t);
	QEventLoop loop;
	Qt::HANDLE other = nullptr;
	QMetaObject::invokeMethod(&worker, [&] {
		other = QThread::currentThreadId();
		QMetaObject::invokeMethod(&loop, [&] { loop.quit(); }, Qt::QueuedConnection);
	}, Qt::QueuedConnection);
	QTimer::singleShot(10000, &loop, [&] { loop.exit(1); });
	int lr = loop.exec();
	check("thread-queued", lr == 0 && other && other != QThread::currentThreadId());
	t.quit();
	t.wait();

	QElapsedTimer et;
	et.start();
	QEventLoop l2;
	QTimer::singleShot(200, &l2, &QEventLoop::quit);
	l2.exec();
	check("timer", et.elapsed() >= 190 && et.elapsed() < 2000, QString::number(et.elapsed()) + QStringLiteral(" ms"));

	QList<int> v(100000);
	std::iota(v.begin(), v.end(), 0);
	QSemaphore sem;
	QAtomicInt sum;
	QThreadPool pool;
	for (int i = 0; i < 4; i++)
		pool.start([&, i] {
			for (int k = i; k < v.size(); k += 4)
				if (v[k] % 7 == 0)
					sum.fetchAndAddRelaxed(1);
			sem.release();
		});
	sem.acquire(4);
	check("threadpool", sum.loadRelaxed() == 14286, QString::number(sum.loadRelaxed()));
}

static void net()
{
	QTcpServer srv;
	bool listening = srv.listen(QHostAddress::LocalHost);
	check("tcp-listen", listening, QString::number(srv.serverPort()));
	QObject::connect(&srv, &QTcpServer::newConnection, [&] {
		QTcpSocket *c = srv.nextPendingConnection();
		QObject::connect(c, &QTcpSocket::readyRead, c, [c] {
			if (!c->readAll().contains("\r\n\r\n"))
				return;
			c->write("HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\n"
			    "Content-Length: 9\r\nConnection: close\r\n\r\nhello-qt\n");
			c->disconnectFromHost();
		});
	});
	QNetworkAccessManager nam;
	QNetworkReply *r = nam.get(QNetworkRequest(QUrl(
	    QStringLiteral("http://127.0.0.1:%1/x").arg(srv.serverPort()))));
	QEventLoop loop;
	QObject::connect(r, &QNetworkReply::finished, &loop, &QEventLoop::quit);
	QTimer::singleShot(15000, &loop, &QEventLoop::quit);
	loop.exec();
	QByteArray body = r->isFinished() ? r->readAll() : QByteArray();
	check("http-get", body == "hello-qt\n",
	    QStringLiteral("status=%1 err=%2").arg(r->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt()).arg(r->errorString()));

	QHostInfo hi = QHostInfo::fromName(QStringLiteral("localhost"));
	check("hostinfo", hi.error() == QHostInfo::NoError && !hi.addresses().isEmpty(),
	    hi.addresses().isEmpty() ? hi.errorString() : hi.addresses().first().toString());
	QStringList ifs;
	for (const QNetworkInterface &i : QNetworkInterface::allInterfaces())
		ifs << i.name();
	check("interfaces", !ifs.isEmpty(), ifs.join(QLatin1Char(',')));
	QUdpSocket u1, u2;
	u1.bind(QHostAddress::LocalHost, 0);
	u2.writeDatagram("dgram", QHostAddress::LocalHost, u1.localPort());
	u1.waitForReadyRead(5000);
	QByteArray dg(64, 0);
	qint64 n = u1.readDatagram(dg.data(), dg.size());
	check("udp", n == 5 && dg.left(5) == "dgram");
	check("tls-backends", true, QSslSocket::availableBackends().join(QLatin1Char(',')) +
	    QStringLiteral(" ssl=") + (QSslSocket::supportsSsl() ? QStringLiteral("yes ") + QSslSocket::sslLibraryVersionString() : QStringLiteral("no")));
}

static void sql()
{
	check("sql-drivers", QSqlDatabase::drivers().contains(QStringLiteral("QSQLITE")),
	    QSqlDatabase::drivers().join(QLatin1Char(',')));
	QSqlDatabase db = QSqlDatabase::addDatabase(QStringLiteral("QSQLITE"));
	db.setDatabaseName(QStringLiteral("/tmp/qt6probe.sqlite"));
	QFile::remove(db.databaseName());
	bool ok = db.open();
	QSqlQuery q(db);
	ok = ok && q.exec(QStringLiteral("CREATE TABLE t(id INTEGER PRIMARY KEY, s TEXT)"));
	ok = ok && q.prepare(QStringLiteral("INSERT INTO t(s) VALUES(?)"));
	q.addBindValue(QString::fromUtf8("\xc3\xb1" "and\xc3\xba"));
	ok = ok && q.exec();
	ok = ok && q.exec(QStringLiteral("SELECT s, sqlite_version() FROM t")) && q.next();
	check("sqlite", ok && q.value(0).toString() == QString::fromUtf8("\xc3\xb1" "and\xc3\xba"),
	    ok ? QStringLiteral("sqlite ") + q.value(1).toString() : db.lastError().text() + q.lastError().text());
}

static void dbus()
{
	QDBusConnection bus = QDBusConnection::sessionBus();
	check("dbus-connect", bus.isConnected(), bus.isConnected() ? bus.baseService() : bus.lastError().message());
	if (!bus.isConnected())
		return;
	QDBusReply<QStringList> names = bus.interface()->registeredServiceNames();
	check("dbus-listnames", names.isValid() && names.value().contains(QStringLiteral("org.freedesktop.DBus")),
	    QString::number(names.value().size()) + QStringLiteral(" names"));
	bool reg = bus.registerService(QStringLiteral("org.ixolo.Qt6Probe"));
	check("dbus-register", reg && bus.interface()->isServiceRegistered(QStringLiteral("org.ixolo.Qt6Probe")));
}

static QImage paintImage(const QString &title)
{
	QImage img(320, 200, QImage::Format_ARGB32_Premultiplied);
	img.fill(QColor(0x20, 0x40, 0x80));
	QPainter p(&img);
	p.setRenderHint(QPainter::Antialiasing);
	QLinearGradient g(0, 0, 320, 200);
	g.setColorAt(0, Qt::yellow);
	g.setColorAt(1, Qt::red);
	p.setBrush(g);
	p.drawEllipse(QRectF(20, 60, 120, 120));
	p.setPen(Qt::white);
	QFont font;
	font.setPixelSize(22);
	p.setFont(font);
	p.drawText(QRect(0, 0, 320, 50), Qt::AlignCenter, title);
	p.end();
	return img;
}

static void gui()
{
	check("platform", true, QGuiApplication::platformName());
	QStringList fams = QFontDatabase::families();
	check("fonts", !fams.isEmpty(), QString::number(fams.size()) + QStringLiteral(" families: ") + fams.mid(0, 4).join(QLatin1Char(',')));
	QFontInfo fi{QFont()};
	check("default-font", !fi.family().isEmpty(), fi.family());
	QImage img = paintImage(QStringLiteral("Qt 6 on Ixolo"));
	int changed = 0;
	for (int y = 0; y < 50; y++)
		for (int x = 0; x < 320; x++)
			if (img.pixel(x, y) != QColor(0x20, 0x40, 0x80).rgb())
				changed++;
	check("text-render", changed > 200, QString::number(changed) + QStringLiteral(" text pixels"));
	QStringList fmts;
	for (const QByteArray &b : QImageWriter::supportedImageFormats())
		fmts << QString::fromLatin1(b);
	check("image-formats", fmts.contains(QStringLiteral("png")) && fmts.contains(QStringLiteral("jpg")), fmts.join(QLatin1Char(',')));
	for (const char *fmt : {"png", "jpg"}) {
		QByteArray buf;
		QBuffer b(&buf);
		b.open(QIODevice::WriteOnly);
		bool w = img.save(&b, fmt);
		QImage back;
		bool r = back.loadFromData(buf, fmt);
		check(fmt[0] == 'p' ? "png-roundtrip" : "jpeg-roundtrip", w && r && back.size() == img.size(),
		    QString::number(buf.size()) + QStringLiteral(" bytes"));
	}
	img.save(QStringLiteral("/tmp/qt6probe.png"));
}

static void widgets()
{
	check("style", QApplication::style() != nullptr, QApplication::style()->name());
	QWidget w;
	auto *lay = new QVBoxLayout(&w);
	auto *lbl = new QLabel(QStringLiteral("Hello from Qt Widgets"));
	auto *le = new QLineEdit(QStringLiteral("edit me"));
	auto *btn = new QPushButton(QStringLiteral("Button"));
	auto *cb = new QComboBox;
	cb->addItems({QStringLiteral("one"), QStringLiteral("two")});
	lay->addWidget(lbl);
	lay->addWidget(le);
	lay->addWidget(cb);
	lay->addWidget(btn);
	w.resize(300, 200);
	w.show();
	QCoreApplication::processEvents();
	bool clicked = false;
	QObject::connect(btn, &QPushButton::clicked, [&] { clicked = true; });
	btn->click();
	QPixmap pm = w.grab();
	check("widget-grab", !pm.isNull() && pm.width() >= 300, QStringLiteral("%1x%2").arg(pm.width()).arg(pm.height()));
	check("button-click", clicked);
	pm.save(QStringLiteral("/tmp/qt6probe-widgets.png"));
}

// A real window on the compositor; stays up for `secs` seconds.
class Canvas : public QWidget {
public:
	int frames = 0;
	QElapsedTimer t;
protected:
	void paintEvent(QPaintEvent *) override
	{
		frames++;
		QPainter p(this);
		p.drawImage(rect(), paintImage(QStringLiteral("Qt 6 on Ixolo (wayland)")));
		p.setPen(Qt::white);
		p.drawText(10, height() - 10, QStringLiteral("frame %1, %2 ms").arg(frames).arg(t.elapsed()));
	}
};

static int wayland(int secs)
{
	check("platform", QGuiApplication::platformName() == QLatin1String("wayland"), QGuiApplication::platformName());
	auto *ni = QGuiApplication::platformNativeInterface();
	Q_UNUSED(ni);
	QScreen *sc = QGuiApplication::primaryScreen();
	check("screen", sc != nullptr, sc ? QStringLiteral("%1 %2x%3 %4").arg(sc->name()).arg(sc->size().width()).arg(sc->size().height()).arg(sc->model()) : QString());
	Canvas c;
	c.t.start();
	c.setWindowTitle(QStringLiteral("qt6probe"));
	c.resize(480, 300);
	c.show();
	QTimer anim;
	QObject::connect(&anim, &QTimer::timeout, &c, [&] { c.update(); });
	anim.start(100);
	bool exposed = false;
	QTimer::singleShot(secs * 1000, qApp, [&] {
		exposed = c.windowHandle() && c.windowHandle()->isExposed();
		QCoreApplication::quit();
	});
	QApplication::exec();
	check("frames", c.frames >= 3, QString::number(c.frames) + QStringLiteral(" paints"));
	check("exposed", exposed);
	return 0;
}

int main(int argc, char **argv)
{
	QString mode = argc > 1 ? QString::fromLocal8Bit(argv[1]) : QStringLiteral("core");
	if (mode == QLatin1String("core") || mode == QLatin1String("net") ||
	    mode == QLatin1String("sql") || mode == QLatin1String("dbus")) {
		QCoreApplication app(argc, argv);
		if (mode == QLatin1String("core")) core();
		else if (mode == QLatin1String("net")) net();
		else if (mode == QLatin1String("sql")) sql();
		else dbus();
	} else if (mode == QLatin1String("gui")) {
		QGuiApplication app(argc, argv);
		gui();
	} else {
		QApplication app(argc, argv);
		if (mode == QLatin1String("widgets")) widgets();
		else wayland(argc > 2 ? atoi(argv[2]) : 15);
	}
	std::printf("QT6PROBE %s %s failures=%d\n", qPrintable(mode), failures ? "FAILED" : "OK", failures);
	return failures;
}

/*
 * SPDX-FileCopyrightText: 2026 Vicy-DE <maier_victor@web.de>
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

#ifndef BLUETOOTHDEVICEMODEL_H
#define BLUETOOTHDEVICEMODEL_H

#include <QAbstractListModel>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusObjectPath>
#include <QHash>
#include <QSet>
#include <QStringList>
#include <QTimer>
#include <functional>

class QDBusServiceWatcher;

typedef QMap<QString, QVariantMap> InterfaceList;
typedef QMap<QDBusObjectPath, InterfaceList> ManagedObjectList;

class BluetoothDevice : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QString path READ path CONSTANT)
    Q_PROPERTY(QString address READ address CONSTANT)
    Q_PROPERTY(QString name READ name NOTIFY changed)
    Q_PROPERTY(QString type READ type NOTIFY changed)
    Q_PROPERTY(bool paired READ paired NOTIFY changed)
    Q_PROPERTY(bool connected READ connected NOTIFY changed)
    Q_PROPERTY(bool audioCapable READ audioCapable NOTIFY changed)
    Q_PROPERTY(bool audio READ audio NOTIFY changed)
    Q_PROPERTY(State state READ state NOTIFY changed)
    Q_PROPERTY(Error error READ error NOTIFY changed)

public:
    enum State { Disconnected, Connected, Pairing, Connecting, Disconnecting };
    Q_ENUM(State)
    enum Error { NoError, PairFailed, ConnectFailed, DisconnectFailed, ForgetFailed };
    Q_ENUM(Error)

    BluetoothDevice(const QString &path, QObject *parent);

    QString path() const { return m_path; }
    QString address() const { return m_address; }
    QString name() const;
    QString type() const;
    bool paired() const { return m_paired; }
    bool connected() const { return m_connected; }
    bool audioCapable() const;
    bool audio() const { return !m_transports.isEmpty(); }
    State state() const;
    Error error() const { return m_error; }

signals:
    void changed();

private:
    friend class BluetoothDeviceModel;

    bool update(const QVariantMap &properties, const QStringList &invalidated = QStringList());

    QString m_path;
    QString m_address;
    QString m_alias;
    QString m_icon;
    QStringList m_uuids;
    bool m_hasName = false;
    bool m_paired = false;
    bool m_connected = false;
    bool m_seen = false;
    quint64 m_order = 0;
    State m_operation = Disconnected;
    Error m_error = NoError;
    QSet<QString> m_transports;
};

class BluetoothDeviceModel : public QAbstractListModel
{
    Q_OBJECT
    Q_PROPERTY(bool discovering READ discovering NOTIFY discoveringChanged)
    Q_PROPERTY(bool searchFailed READ searchFailed NOTIFY discoveringChanged)
    Q_PROPERTY(int nearbyCount READ nearbyCount NOTIFY nearbyCountChanged)
    Q_PROPERTY(QString audioDevice READ audioDevice NOTIFY audioDeviceChanged)

public:
    enum Roles {
        DeviceRole = Qt::UserRole + 1,
        PathRole,
        NameRole,
        TypeRole,
        PairedRole,
        ConnectedRole,
        AudioRole,
        StateRole,
        ErrorRole
    };

    explicit BluetoothDeviceModel(QObject *parent = nullptr);
    BluetoothDeviceModel(const QDBusConnection &bus, QObject *parent = nullptr);
    ~BluetoothDeviceModel() override;

    int rowCount(const QModelIndex &parent = QModelIndex()) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

    bool discovering() const;
    bool searchFailed() const { return m_searchFailed; }
    int nearbyCount() const { return m_nearbyCount; }
    QString audioDevice() const { return m_audioDevice; }

    Q_INVOKABLE void startDiscovery();
    Q_INVOKABLE void stopDiscovery();
    Q_INVOKABLE void pair(const QString &path);
    Q_INVOKABLE void connectDevice(const QString &path);
    Q_INVOKABLE void disconnectDevice(const QString &path);
    Q_INVOKABLE void forget(const QString &path);

signals:
    void discoveringChanged();
    void nearbyCountChanged();
    void audioDeviceChanged();

private slots:
    void onServiceRegistered();
    void onServiceUnregistered();
    void onInterfacesAdded(const QDBusObjectPath &path, const InterfaceList &interfaces);
    void onInterfacesRemoved(const QDBusObjectPath &path, const QStringList &interfaces);
    void onPropertiesChanged(const QString &interface, const QVariantMap &changed,
                             const QStringList &invalidated, const QDBusMessage &message);

private:
    void call(const QDBusMessage &message, int timeout,
              std::function<void(const QDBusMessage &)> done = nullptr);
    void addInterfaces(const QString &path, const InterfaceList &interfaces);
    void addTransport(const QString &path, const QVariantMap &properties);
    void removeTransport(const QString &path);
    void removeDevice(const QString &path);
    void clear();
    void deviceChanged(BluetoothDevice *device);
    bool lessThan(const BluetoothDevice *a, const BluetoothDevice *b) const;
    bool isListed(const BluetoothDevice *device) const;
    void updateNearbyCount();
    void updateAudioDevice();
    void setOperation(BluetoothDevice *device, BluetoothDevice::State operation,
                      BluetoothDevice::Error error = BluetoothDevice::NoError);
    void finishOperation(const QString &path, BluetoothDevice::Error error);
    void connectPaired(const QString &path, const QString &profile = QString());

    QDBusConnection m_bus;
    QDBusServiceWatcher *m_watcher;
    QString m_adapter;
    QHash<QString, BluetoothDevice *> m_devices;
    QHash<QString, QString> m_transports;
    QList<BluetoothDevice *> m_rows;
    quint64 m_order = 0;
    int m_nearbyCount = 0;
    QString m_audioDevice;

    QTimer m_discoveryTimer;
    bool m_discovering = false;
    bool m_startPending = false;
    bool m_cancelStart = false;
    bool m_searchFailed = false;
};

Q_DECLARE_METATYPE(InterfaceList)
Q_DECLARE_METATYPE(ManagedObjectList)

#endif // BLUETOOTHDEVICEMODEL_H

/*
 * SPDX-FileCopyrightText: 2026 Vicy-DE <maier_victor@web.de>
 *
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

#include "bluetoothdevicemodel.h"

#include <QDBusMetaType>
#include <QDBusPendingCallWatcher>
#include <QDBusServiceWatcher>
#include <QDBusVariant>
#include <QPointer>
#include <algorithm>

namespace {

const QString Service = QStringLiteral("org.bluez");
const QString AdapterInterface = QStringLiteral("org.bluez.Adapter1");
const QString DeviceInterface = QStringLiteral("org.bluez.Device1");
const QString TransportInterface = QStringLiteral("org.bluez.MediaTransport1");
const QString PropertiesInterface = QStringLiteral("org.freedesktop.DBus.Properties");
const QString ObjectManagerInterface = QStringLiteral("org.freedesktop.DBus.ObjectManager");

const int DiscoveryTime = 20000;
const int PairTimeout = 120000;
const int ConnectTimeout = 60000;
const int DefaultTimeout = 25000;

QString uuid(quint16 shortUuid)
{
    return QStringLiteral("0000%1-0000-1000-8000-00805f9b34fb").arg(shortUuid, 4, 16, QLatin1Char('0'));
}

// Remote roles that take audio from the watch: A2DP sink, HSP headset, HFP hands-free.
const QStringList AudioSinkUuids = { uuid(0x110b), uuid(0x1108), uuid(0x111e) };
// Local roles of a transport that sends audio: A2DP source, HFP and HSP gateway.
const QStringList AudioSourceUuids = { uuid(0x110a), uuid(0x111f), uuid(0x1112) };

QDBusMessage methodCall(const QString &path, const QString &interface, const QString &method)
{
    return QDBusMessage::createMethodCall(Service, path, interface, method);
}

bool failed(const QDBusMessage &reply, const QString &harmlessError = QString())
{
    return reply.type() != QDBusMessage::ReplyMessage
        && (harmlessError.isEmpty() || reply.errorName() != harmlessError);
}

}

BluetoothDevice::BluetoothDevice(const QString &path, QObject *parent)
    : QObject(parent)
    , m_path(path)
{
}

QString BluetoothDevice::name() const
{
    return m_alias.isEmpty() ? m_address : m_alias;
}

QString BluetoothDevice::type() const
{
    if (m_icon == QLatin1String("audio-headset") || m_icon == QLatin1String("audio-headphones"))
        return QStringLiteral("headphones");
    if (m_icon.startsWith(QLatin1String("audio-")))
        return QStringLiteral("speaker");
    if (m_icon == QLatin1String("phone"))
        return QStringLiteral("phone");
    if (m_icon == QLatin1String("computer"))
        return QStringLiteral("computer");
    return QStringLiteral("other");
}

bool BluetoothDevice::audioCapable() const
{
    if (m_icon.startsWith(QLatin1String("audio-")))
        return true;
    for (const QString &uuid : m_uuids) {
        if (AudioSinkUuids.contains(uuid.toLower()))
            return true;
    }
    return false;
}

BluetoothDevice::State BluetoothDevice::state() const
{
    if (m_operation != Disconnected)
        return m_operation;
    return m_connected ? Connected : Disconnected;
}

bool BluetoothDevice::update(const QVariantMap &properties, const QStringList &invalidated)
{
    bool changed = false;
    auto set = [&changed](auto &field, const auto &value) {
        if (field != value) {
            field = value;
            changed = true;
        }
    };

    if (properties.contains(QStringLiteral("Address")))
        set(m_address, properties.value(QStringLiteral("Address")).toString());
    if (properties.contains(QStringLiteral("Alias")))
        set(m_alias, properties.value(QStringLiteral("Alias")).toString());
    if (properties.contains(QStringLiteral("Name")))
        set(m_hasName, true);
    if (invalidated.contains(QStringLiteral("Name")))
        set(m_hasName, false);
    if (properties.contains(QStringLiteral("Icon")))
        set(m_icon, properties.value(QStringLiteral("Icon")).toString());
    if (invalidated.contains(QStringLiteral("Icon")))
        set(m_icon, QString());
    if (properties.contains(QStringLiteral("UUIDs")))
        set(m_uuids, properties.value(QStringLiteral("UUIDs")).toStringList());

    const bool wasPaired = m_paired;
    const bool wasConnected = m_connected;
    if (properties.contains(QStringLiteral("Paired")))
        set(m_paired, properties.value(QStringLiteral("Paired")).toBool());
    if (properties.contains(QStringLiteral("Connected")))
        set(m_connected, properties.value(QStringLiteral("Connected")).toBool());
    if (m_paired != wasPaired || m_connected != wasConnected)
        m_error = NoError;

    return changed;
}

BluetoothDeviceModel::BluetoothDeviceModel(QObject *parent)
    : BluetoothDeviceModel(QDBusConnection::systemBus(), parent)
{
}

BluetoothDeviceModel::BluetoothDeviceModel(const QDBusConnection &bus, QObject *parent)
    : QAbstractListModel(parent)
    , m_bus(bus)
    , m_watcher(new QDBusServiceWatcher(Service, bus, QDBusServiceWatcher::WatchForOwnerChange, this))
{
    qDBusRegisterMetaType<InterfaceList>();
    qDBusRegisterMetaType<ManagedObjectList>();

    m_discoveryTimer.setSingleShot(true);
    m_discoveryTimer.setInterval(DiscoveryTime);
    connect(&m_discoveryTimer, &QTimer::timeout, this, &BluetoothDeviceModel::stopDiscovery);

    connect(m_watcher, &QDBusServiceWatcher::serviceRegistered, this, &BluetoothDeviceModel::onServiceRegistered);
    connect(m_watcher, &QDBusServiceWatcher::serviceUnregistered, this, &BluetoothDeviceModel::onServiceUnregistered);

    m_bus.connect(Service, QStringLiteral("/"), ObjectManagerInterface, QStringLiteral("InterfacesAdded"),
                  this, SLOT(onInterfacesAdded(QDBusObjectPath,InterfaceList)));
    m_bus.connect(Service, QStringLiteral("/"), ObjectManagerInterface, QStringLiteral("InterfacesRemoved"),
                  this, SLOT(onInterfacesRemoved(QDBusObjectPath,QStringList)));
    m_bus.connect(Service, QString(), PropertiesInterface, QStringLiteral("PropertiesChanged"),
                  this, SLOT(onPropertiesChanged(QString,QVariantMap,QStringList,QDBusMessage)));

    onServiceRegistered();
}

BluetoothDeviceModel::~BluetoothDeviceModel()
{
    if (m_discovering)
        m_bus.send(methodCall(m_adapter, AdapterInterface, QStringLiteral("StopDiscovery")));
}

int BluetoothDeviceModel::rowCount(const QModelIndex &parent) const
{
    return parent.isValid() ? 0 : m_rows.count();
}

QVariant BluetoothDeviceModel::data(const QModelIndex &index, int role) const
{
    if (!index.isValid() || index.row() >= m_rows.count())
        return QVariant();

    BluetoothDevice *device = m_rows.at(index.row());
    switch (role) {
    case DeviceRole:
        return QVariant::fromValue(static_cast<QObject *>(device));
    case PathRole:
        return device->path();
    case NameRole:
        return device->name();
    case TypeRole:
        return device->type();
    case PairedRole:
        return device->paired();
    case ConnectedRole:
        return device->connected();
    case AudioRole:
        return device->audio();
    case StateRole:
        return int(device->state());
    case ErrorRole:
        return int(device->error());
    }
    return QVariant();
}

QHash<int, QByteArray> BluetoothDeviceModel::roleNames() const
{
    return {
        { DeviceRole, "device" },
        { PathRole, "path" },
        { NameRole, "name" },
        { TypeRole, "type" },
        { PairedRole, "paired" },
        { ConnectedRole, "connected" },
        { AudioRole, "audio" },
        { StateRole, "state" },
        { ErrorRole, "error" },
    };
}

void BluetoothDeviceModel::call(const QDBusMessage &message, int timeout,
                                std::function<void(const QDBusMessage &)> done)
{
    auto *watcher = new QDBusPendingCallWatcher(m_bus.asyncCall(message, timeout), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [watcher, done]() {
        watcher->deleteLater();
        if (done)
            done(watcher->reply());
    });
}

void BluetoothDeviceModel::onServiceRegistered()
{
    call(methodCall(QStringLiteral("/"), ObjectManagerInterface, QStringLiteral("GetManagedObjects")),
         DefaultTimeout, [this](const QDBusMessage &reply) {
        if (failed(reply) || reply.arguments().isEmpty())
            return;
        const ManagedObjectList objects = qdbus_cast<ManagedObjectList>(reply.arguments().constFirst());
        for (auto it = objects.cbegin(); it != objects.cend(); ++it)
            addInterfaces(it.key().path(), it.value());
    });
}

void BluetoothDeviceModel::onServiceUnregistered()
{
    m_discoveryTimer.stop();
    m_discovering = false;
    m_startPending = false;
    clear();
    emit discoveringChanged();
}

void BluetoothDeviceModel::clear()
{
    beginResetModel();
    m_rows.clear();
    qDeleteAll(m_devices);
    m_devices.clear();
    m_transports.clear();
    m_adapter.clear();
    endResetModel();
    updateNearbyCount();
    updateAudioDevice();
}

void BluetoothDeviceModel::onInterfacesAdded(const QDBusObjectPath &path, const InterfaceList &interfaces)
{
    addInterfaces(path.path(), interfaces);
}

void BluetoothDeviceModel::onInterfacesRemoved(const QDBusObjectPath &path, const QStringList &interfaces)
{
    if (interfaces.contains(TransportInterface))
        removeTransport(path.path());
    if (interfaces.contains(DeviceInterface))
        removeDevice(path.path());
    if (interfaces.contains(AdapterInterface) && path.path() == m_adapter) {
        m_discoveryTimer.stop();
        m_discovering = false;
        emit discoveringChanged();
        m_adapter.clear();
    }
}

void BluetoothDeviceModel::addInterfaces(const QString &path, const InterfaceList &interfaces)
{
    if (interfaces.contains(AdapterInterface) && m_adapter.isEmpty())
        m_adapter = path;

    if (interfaces.contains(DeviceInterface)) {
        const QVariantMap properties = interfaces.value(DeviceInterface);
        BluetoothDevice *device = m_devices.value(path);
        if (!device) {
            device = new BluetoothDevice(path, this);
            m_devices.insert(path, device);
            for (auto it = m_transports.cbegin(); it != m_transports.cend(); ++it) {
                if (it.value() == path)
                    device->m_transports.insert(it.key());
            }
        }
        device->update(properties);
        if (discovering() && properties.contains(QStringLiteral("RSSI")))
            device->m_seen = true;
        deviceChanged(device);
    }

    if (interfaces.contains(TransportInterface))
        addTransport(path, interfaces.value(TransportInterface));
}

void BluetoothDeviceModel::onPropertiesChanged(const QString &interface, const QVariantMap &changed,
                                               const QStringList &invalidated, const QDBusMessage &message)
{
    const QString path = message.path();

    if (interface == DeviceInterface) {
        BluetoothDevice *device = m_devices.value(path);
        if (!device)
            return;
        bool update = device->update(changed, invalidated);
        if (discovering() && !device->m_seen && changed.contains(QStringLiteral("RSSI"))) {
            device->m_seen = true;
            update = true;
        }
        if (update)
            deviceChanged(device);
    } else if (interface == AdapterInterface && path == m_adapter) {
        if (changed.contains(QStringLiteral("Powered")) && !changed.value(QStringLiteral("Powered")).toBool()
                && m_discovering) {
            m_discoveryTimer.stop();
            m_discovering = false;
            emit discoveringChanged();
        }
    }
}

void BluetoothDeviceModel::addTransport(const QString &path, const QVariantMap &properties)
{
    if (!AudioSourceUuids.contains(properties.value(QStringLiteral("UUID")).toString().toLower()))
        return;

    QString devicePath = properties.value(QStringLiteral("Device")).value<QDBusObjectPath>().path();
    if (devicePath.isEmpty())
        devicePath = path.section(QLatin1Char('/'), 0, 4);
    m_transports.insert(path, devicePath);

    if (BluetoothDevice *device = m_devices.value(devicePath)) {
        device->m_transports.insert(path);
        device->m_error = BluetoothDevice::NoError;
        deviceChanged(device);
    }
}

void BluetoothDeviceModel::removeTransport(const QString &path)
{
    if (BluetoothDevice *device = m_devices.value(m_transports.take(path))) {
        if (device->m_transports.remove(path)) {
            device->m_error = BluetoothDevice::NoError;
            deviceChanged(device);
        }
    }
}

void BluetoothDeviceModel::removeDevice(const QString &path)
{
    BluetoothDevice *device = m_devices.take(path);
    if (!device)
        return;

    const int row = m_rows.indexOf(device);
    if (row >= 0) {
        beginRemoveRows(QModelIndex(), row, row);
        m_rows.removeAt(row);
        endRemoveRows();
    }
    delete device;
    updateNearbyCount();
    updateAudioDevice();
}

bool BluetoothDeviceModel::isListed(const BluetoothDevice *device) const
{
    return device->m_paired || (device->m_seen && device->m_hasName);
}

bool BluetoothDeviceModel::lessThan(const BluetoothDevice *a, const BluetoothDevice *b) const
{
    if (a->m_paired != b->m_paired)
        return a->m_paired;
    if (a->m_paired) {
        const int order = QString::localeAwareCompare(a->name(), b->name());
        return order != 0 ? order < 0 : a->m_path < b->m_path;
    }
    if (a->audioCapable() != b->audioCapable())
        return a->audioCapable();
    return a->m_order < b->m_order;
}

void BluetoothDeviceModel::deviceChanged(BluetoothDevice *device)
{
    const int row = m_rows.indexOf(device);

    if (!isListed(device)) {
        if (row >= 0) {
            beginRemoveRows(QModelIndex(), row, row);
            m_rows.removeAt(row);
            endRemoveRows();
        }
    } else {
        if (!device->m_paired && device->m_order == 0)
            device->m_order = ++m_order;

        if (row >= 0)
            m_rows.removeAt(row);
        const int to = std::lower_bound(m_rows.cbegin(), m_rows.cend(), device,
                                        [this](const BluetoothDevice *a, const BluetoothDevice *b) {
                                            return lessThan(a, b);
                                        }) - m_rows.cbegin();
        if (row < 0) {
            beginInsertRows(QModelIndex(), to, to);
            m_rows.insert(to, device);
            endInsertRows();
        } else {
            m_rows.insert(row, device);
            if (to != row) {
                beginMoveRows(QModelIndex(), row, row, QModelIndex(), to > row ? to + 1 : to);
                m_rows.move(row, to);
                endMoveRows();
            }
            emit dataChanged(index(to), index(to));
        }
    }

    updateNearbyCount();
    updateAudioDevice();
    emit device->changed();
}

void BluetoothDeviceModel::updateNearbyCount()
{
    const int count = std::count_if(m_rows.cbegin(), m_rows.cend(),
                                    [](const BluetoothDevice *device) { return !device->m_paired; });
    if (count != m_nearbyCount) {
        m_nearbyCount = count;
        emit nearbyCountChanged();
    }
}

void BluetoothDeviceModel::updateAudioDevice()
{
    QString name;
    for (const BluetoothDevice *device : std::as_const(m_rows)) {
        if (device->audio()) {
            name = device->name();
            break;
        }
    }
    if (name != m_audioDevice) {
        m_audioDevice = name;
        emit audioDeviceChanged();
    }
}

bool BluetoothDeviceModel::discovering() const
{
    return m_discovering || (m_startPending && !m_cancelStart);
}

void BluetoothDeviceModel::startDiscovery()
{
    if (m_startPending && m_cancelStart) {
        m_cancelStart = false;
        emit discoveringChanged();
        return;
    }
    if (m_discovering || m_startPending || m_adapter.isEmpty())
        return;

    m_startPending = true;
    m_cancelStart = false;
    m_searchFailed = false;
    for (BluetoothDevice *device : std::as_const(m_devices)) {
        if (device->m_seen) {
            device->m_seen = false;
            device->m_order = 0;
            deviceChanged(device);
        }
    }
    emit discoveringChanged();

    QDBusMessage filter = methodCall(m_adapter, AdapterInterface, QStringLiteral("SetDiscoveryFilter"));
    filter << QVariantMap { { QStringLiteral("Transport"), QStringLiteral("bredr") } };
    call(filter, DefaultTimeout);

    // The reply may come after this model is gone: the discovery it started must still be stopped.
    QPointer<BluetoothDeviceModel> self(this);
    const QDBusConnection bus = m_bus;
    const QString adapter = m_adapter;
    auto *watcher = new QDBusPendingCallWatcher(
        m_bus.asyncCall(methodCall(adapter, AdapterInterface, QStringLiteral("StartDiscovery")), DefaultTimeout));
    connect(watcher, &QDBusPendingCallWatcher::finished, watcher, [self, bus, adapter, watcher]() {
        watcher->deleteLater();
        const bool started = !watcher->isError();
        if (!self || self->m_cancelStart) {
            if (started)
                bus.send(methodCall(adapter, AdapterInterface, QStringLiteral("StopDiscovery")));
            if (self) {
                self->m_startPending = false;
                self->m_cancelStart = false;
            }
            return;
        }
        self->m_startPending = false;
        if (started) {
            self->m_discovering = true;
            self->m_discoveryTimer.start();
        } else {
            self->m_searchFailed = true;
        }
        emit self->discoveringChanged();
    });
}

void BluetoothDeviceModel::stopDiscovery()
{
    if (m_startPending) {
        if (!m_cancelStart) {
            m_cancelStart = true;
            emit discoveringChanged();
        }
        return;
    }
    if (!m_discovering)
        return;

    m_discoveryTimer.stop();
    m_discovering = false;
    call(methodCall(m_adapter, AdapterInterface, QStringLiteral("StopDiscovery")), DefaultTimeout);
    emit discoveringChanged();
}

void BluetoothDeviceModel::setOperation(BluetoothDevice *device, BluetoothDevice::State operation,
                                        BluetoothDevice::Error error)
{
    device->m_operation = operation;
    device->m_error = error;
    deviceChanged(device);
}

void BluetoothDeviceModel::finishOperation(const QString &path, BluetoothDevice::Error error)
{
    if (BluetoothDevice *device = m_devices.value(path))
        setOperation(device, BluetoothDevice::Disconnected, error);
}

void BluetoothDeviceModel::pair(const QString &path)
{
    BluetoothDevice *device = m_devices.value(path);
    if (!device || device->m_operation != BluetoothDevice::Disconnected)
        return;

    stopDiscovery();
    setOperation(device, BluetoothDevice::Pairing);
    call(methodCall(path, DeviceInterface, QStringLiteral("Pair")), PairTimeout,
         [this, path](const QDBusMessage &reply) {
        if (failed(reply, QStringLiteral("org.bluez.Error.AlreadyExists"))) {
            finishOperation(path, BluetoothDevice::PairFailed);
            return;
        }
        QDBusMessage trust = methodCall(path, PropertiesInterface, QStringLiteral("Set"));
        trust << DeviceInterface << QStringLiteral("Trusted") << QVariant::fromValue(QDBusVariant(true));
        call(trust, DefaultTimeout);

        const BluetoothDevice *device = m_devices.value(path);
        if (device && device->audioCapable())
            connectPaired(path);
        else
            finishOperation(path, BluetoothDevice::NoError);
    });
}

void BluetoothDeviceModel::connectDevice(const QString &path)
{
    BluetoothDevice *device = m_devices.value(path);
    if (!device || device->m_operation != BluetoothDevice::Disconnected)
        return;

    stopDiscovery();
    if (device->m_connected && device->audioCapable() && !device->audio())
        connectPaired(path, uuid(0x110b));
    else
        connectPaired(path);
}

void BluetoothDeviceModel::connectPaired(const QString &path, const QString &profile)
{
    BluetoothDevice *device = m_devices.value(path);
    if (!device)
        return;

    QDBusMessage message = methodCall(path, DeviceInterface, QStringLiteral("Connect"));
    if (!profile.isEmpty()) {
        message = methodCall(path, DeviceInterface, QStringLiteral("ConnectProfile"));
        message << profile;
    }
    setOperation(device, BluetoothDevice::Connecting);
    call(message, ConnectTimeout, [this, path](const QDBusMessage &reply) {
        finishOperation(path, failed(reply) ? BluetoothDevice::ConnectFailed : BluetoothDevice::NoError);
    });
}

void BluetoothDeviceModel::disconnectDevice(const QString &path)
{
    BluetoothDevice *device = m_devices.value(path);
    if (!device || device->m_operation != BluetoothDevice::Disconnected)
        return;

    setOperation(device, BluetoothDevice::Disconnecting);
    call(methodCall(path, DeviceInterface, QStringLiteral("Disconnect")), DefaultTimeout,
         [this, path](const QDBusMessage &reply) {
        finishOperation(path, failed(reply) ? BluetoothDevice::DisconnectFailed : BluetoothDevice::NoError);
    });
}

void BluetoothDeviceModel::forget(const QString &path)
{
    BluetoothDevice *device = m_devices.value(path);
    if (!device || m_adapter.isEmpty())
        return;

    device->m_error = BluetoothDevice::NoError;
    deviceChanged(device);
    QDBusMessage message = methodCall(m_adapter, AdapterInterface, QStringLiteral("RemoveDevice"));
    message << QVariant::fromValue(QDBusObjectPath(path));
    call(message, DefaultTimeout, [this, path](const QDBusMessage &reply) {
        if (failed(reply))
            finishOperation(path, BluetoothDevice::ForgetFailed);
    });
}

#!/usr/bin/env python3
"""Fixes in IHSlib where two of its threads meet: steam_stream_fix.py <ihslib folder>

A message to the PC is repeated after 10 ms unless the PC says it has it. When the answer came in that moment, the thread
of the timer and the one of the network both freed the message: the app crashed, or the timer stopped and the stream
could not be ended. It took a while with little to send, and seconds with a gamepad.
The lock of a session's timer now covers all of it. Order of the locks: timer, session, gamepad, queues.
"""
import os, sys

root = os.path.join(sys.argv[1], "src")


def edit(name, *changes):
    path = os.path.join(root, name)
    text = open(path, encoding="utf-8").read()
    for old, new in changes:
        if text.count(old) != 1:
            sys.exit("The library looks different: %s: %d times: %s" % (name, text.count(old), old))
        text = text.replace(old, new)
    open(path, "w", encoding="utf-8").write(text)


# The timer: a lock for the others. And its thread ends by itself: it was waited for, by two at once when a stream started
# while the search for PCs was still closing, and then freed twice
edit("ihs_timer.h", ("IHS_Timer *IHS_TimerCreate();", "IHS_Timer *IHS_TimerCreate();\n\nvoid CrystallTimerLock(IHS_Timer *timer);\n\nvoid CrystallTimerUnlock(IHS_Timer *timer);"))
edit("ihs_timer.c",
     ("void IHS_TimerInit() {", """void CrystallThreadForget(IHS_Thread *thread);

void CrystallTimerLock(IHS_Timer *timer) { IHS_MutexLock(timer->mutex); }

void CrystallTimerUnlock(IHS_Timer *timer) { IHS_MutexUnlock(timer->mutex); }

void IHS_TimerInit() {"""),
     ("""    // All timer are removed
    if (IHS_QueueIsEmpty(state.timers)) {
        IHS_MutexUnlock(state.lock);
        IHS_ThreadJoin(state.thread);

        IHS_MutexLock(state.lock);
        state.thread = NULL;
    }
""", ""),
     ("""                                     (IHS_QueueConsumerFunction *) TimerDestroy, NULL);
        IHS_MutexUnlock(state.lock);
        usleep(1000);
""", """                                     (IHS_QueueConsumerFunction *) TimerDestroy, NULL);
        if (iterated == 0) {
            CrystallThreadForget(state.thread);
            state.thread = NULL;
        }
        IHS_MutexUnlock(state.lock);
        usleep(1000);
"""))

edit("session/retransmission.c",
     ("    PendingRetransmission *pending = IHS_QueueItemObtain(retransmission->queue);\n",
      "    CrystallTimerLock(retransmission->session->timers);\n    PendingRetransmission *pending = IHS_QueueItemObtain(retransmission->queue);\n"),
     ("""                   pending->packet.header.fragmentId, pending->packet.header.retransmitCount);
    return true;
""", """                   pending->packet.header.fragmentId, pending->packet.header.retransmitCount);
    CrystallTimerUnlock(retransmission->session->timers);
    return true;
"""),
     ("    IHS_MutexLock(retransmission->lock);\n    PendingRetransmission *match =",
      "    CrystallTimerLock(retransmission->session->timers);\n    IHS_MutexLock(retransmission->lock);\n    PendingRetransmission *match ="),
     ("    if (match == NULL) {\n        return false;\n", "    if (match == NULL) {\n        CrystallTimerUnlock(retransmission->session->timers);\n        return false;\n"),
     ("""        match->task = NULL;
        IHS_TimerTaskStopImmediate(task);
    }
    return true;
""", """        match->task = NULL;
        IHS_TimerTaskStopImmediate(task);
    }
    CrystallTimerUnlock(retransmission->session->timers);
    return true;
"""))

# The end of a session, from the PC and from here at once
edit("session/channels/ch_discovery.c",
     ("    if (discoveryCh->disconnectTimerTask != NULL) {\n", "    CrystallTimerLock(channel->session->timers);\n    if (discoveryCh->disconnectTimerTask != NULL) {\n"),
     ("        IHS_TimerTaskStopImmediate(discoveryCh->disconnectTimerTask);\n    }\n",
      "        IHS_TimerTaskStopImmediate(discoveryCh->disconnectTimerTask);\n    }\n    CrystallTimerUnlock(channel->session->timers);\n"),
     ("    discoveryCh->disconnectTimerTask = IHS_TimerTaskStart(channel->session->timers, DisconnectTimerRun,\n"
      "                                                          DisconnectTimerEnd, 0, channel);\n",
      "    CrystallTimerLock(channel->session->timers);\n    if (discoveryCh->disconnectTimerTask == NULL) {\n"
      "        discoveryCh->disconnectTimerTask = IHS_TimerTaskStart(channel->session->timers, DisconnectTimerRun,\n"
      "                                                              DisconnectTimerEnd, 0, channel);\n    }\n"
      "    CrystallTimerUnlock(channel->session->timers);\n"),
     ("    IHS_BaseLock((IHS_Base *) session);\n    if (session->base.interrupted) {\n        IHS_BaseUnlock((IHS_Base *) session);\n",
      "    CrystallTimerLock(session->timers);\n    IHS_BaseLock((IHS_Base *) session);\n    if (session->base.interrupted) {\n"
      "        IHS_BaseUnlock((IHS_Base *) session);\n        CrystallTimerUnlock(session->timers);\n"),
     ("    IHS_SessionInterrupt(session);\n    IHS_BaseUnlock((IHS_Base *) session);\n",
      "    IHS_SessionInterrupt(session);\n    IHS_BaseUnlock((IHS_Base *) session);\n    CrystallTimerUnlock(session->timers);\n"))

# Fingers, the gamepad and answers send from different threads: numbers and order have to stay together
edit("session/channels/ch_control.c",
     ("""bool IHS_SessionChannelControlSend(IHS_SessionChannel *channel, EStreamControlMessage type,
                                   const ProtobufCMessage *message, int32_t packetId) {
""", """static bool SendInOrder(IHS_SessionChannel *channel, EStreamControlMessage type, const ProtobufCMessage *message,
                        int32_t packetId);

bool IHS_SessionChannelControlSend(IHS_SessionChannel *channel, EStreamControlMessage type,
                                   const ProtobufCMessage *message, int32_t packetId) {
    IHS_MutexLock(channel->session->sendQueueMutex);
    bool sent = SendInOrder(channel, type, message, packetId);
    IHS_MutexUnlock(channel->session->sendQueueMutex);
    return sent;
}

static bool SendInOrder(IHS_SessionChannel *channel, EStreamControlMessage type, const ProtobufCMessage *message,
                        int32_t packetId) {
"""))

# The PC lets go of the gamepad while it is being read
edit("hid/manager.c",
     ("""        if (managed->device->cls->poll == NULL) continue;
        IHS_HIDDeviceLock(managed->device);
""", """        IHS_MutexLock(managed->lock);
        if (managed->closed || managed->device->cls->poll == NULL) {
            IHS_MutexUnlock(managed->lock);
            continue;
        }
"""),
     ("        IHS_HIDDeviceUnlock(managed->device);\n", "        IHS_MutexUnlock(managed->lock);\n"))
edit("hid/device.c",
     ("    IHS_HIDDevice *device = managed->device;\n    assert(managed->manager != NULL);\n    device->cls->close(device);\n",
      "    IHS_MutexLock(managed->lock);\n    if (managed->closed) {\n        IHS_MutexUnlock(managed->lock);\n        return;\n    }\n"
      "    IHS_HIDDevice *device = managed->device;\n    assert(managed->manager != NULL);\n    device->cls->close(device);\n"),
     ("    device->managed = NULL;\n    device->cls->free(device);\n", "    device->managed = NULL;\n    device->cls->free(device);\n    IHS_MutexUnlock(managed->lock);\n"))

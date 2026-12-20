// SPDX-FileCopyrightText: 2026 Sudo Apt Holdings LLC
// SPDX-License-Identifier: Apache-2.0
const csrf = document.querySelector('meta[name="csrf-token"]').content;
const socket = new LiveView.LiveSocket("/live", Phoenix.Socket, {params: {_csrf_token: csrf}});
socket.connect();

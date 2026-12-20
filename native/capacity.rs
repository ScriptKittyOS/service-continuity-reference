// SPDX-FileCopyrightText: 2026 Sudo Apt Holdings LLC
// SPDX-License-Identifier: Apache-2.0

//! Optional availability hint. One 12-bit occupied mask, big endian, per request.
//! One byte response: first open adjacent pair's index, or 255. No ticket data.
#![forbid(unsafe_code)]
use std::io::{self, Read, Write};

fn pair(mask: u16) -> u8 {
    (0..11).find(|i| mask & (3 << i) == 0).unwrap_or(255)
}

fn main() -> io::Result<()> {
    let mut input = io::stdin().lock();
    let mut output = io::stdout().lock();
    let mut buf = [0u8; 2];
    loop {
        match input.read_exact(&mut buf) {
            Ok(()) => {
                let mask = u16::from_be_bytes(buf);
                if mask > 4095 {
                    return Err(io::ErrorKind::InvalidData.into());
                }
                output.write_all(&[pair(mask)])?;
                output.flush()?;
            }
            Err(e) if e.kind() == io::ErrorKind::UnexpectedEof => return Ok(()),
            Err(e) => return Err(e),
        }
    }
}

#[test]
fn all_twelve_slot_schedules() {
    for mask in 0..4096 {
        let free: Vec<bool> = (0..12).map(|i| mask & (1 << i) == 0).collect();
        let reference = free.windows(2).position(|w| w == [true, true]);
        assert_eq!(
            pair(mask),
            reference.map_or(255, |i| u8::try_from(i).expect("index is below 12"))
        );
    }
}

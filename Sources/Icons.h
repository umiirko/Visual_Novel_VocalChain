#pragma once

#import <AppKit/AppKit.h>

// 장소 0–6, 해 7, 초승달 8. 범위 밖의 번호는 nil을 반환한다.
NSImage* WAIcon(int index);

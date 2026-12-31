#include "fuzz_input.h"

#include "wasm/wasm_vm.h"

using namespace mh;
using namespace mh::wasm;

namespace {

struct Activation {
    u32 remainingCalls { 2000 };
    u32 remainingChecks { 1 };
};

bool callHost(void*, void* opaque, u32, const FuncType& signature, const Value* arguments, Value* results, Error& error)
{
    auto& activation = *static_cast<Activation*>(opaque);
    fuzz::consume(arguments, signature.params.size() * sizeof(Value));
    if (!activation.remainingCalls--) {
        error.set(ErrorKind::Runtime, "stopped");
        return false;
    }
    for (usize index = 0; index < signature.results.size(); ++index)
        results[index] = Value::zero(signature.results[index]);
    return true;
}

void retainInTable(void*, Table& table, Instance& instance)
{
    table.addReferencedInstance(instance);
}

bool shouldContinue(void* opaque)
{
    return static_cast<Activation*>(opaque)->remainingChecks-- > 0;
}

bool supplyImports(const Module& module, ImportedObjects& objects)
{
    Error error;
    for (const ImportDesc& wanted : module.imports()) {
        if (wanted.kind == ExternalKind::Memory) {
            Ref<Memory> memory = wanted.memoryLimits.initial <= 256 ? Memory::create(wanted.memoryLimits, error) : Ref<Memory>();
            if (!memory)
                return false;
            objects.memories.push(move(memory));
        } else if (wanted.kind == ExternalKind::Table) {
            Ref<Table> table = wanted.tableType.limits.initial <= 4096 ? Table::create(wanted.tableType, error) : Ref<Table>();
            if (!table)
                return false;
            objects.tables.push(move(table));
        } else if (wanted.kind == ExternalKind::Global) {
            objects.globals.push(Global::create(wanted.globalType, Value::zero(wanted.globalType.type)));
        }
    }
    return true;
}

}

extern "C" int LLVMFuzzerTestOneInput(const u8* data, size_t size)
{
    Error error;
    Ref<Module> module = Module::compile(data, size, error);
    if (!module)
        return 0;
    for (const Limits& limits : module->memories()) {
        if (limits.initial > 256)
            return 0;
    }
    for (const TableType& table : module->tables()) {
        if (table.limits.initial > 4096)
            return 0;
    }
    ImportedObjects objects;
    if (!supplyImports(*module, objects))
        return 0;
    const HostInterface host { nullptr, &callHost, &retainInTable, &shouldContinue };
    Ref<Instance> instance = Instance::create(module, host, objects, error);
    if (!instance)
        return 0;
    Activation activation;
    instance->initialize(&activation, error);
    const u32 count = module->importedFuncCount() + static_cast<u32>(module->funcTypes().size());
    for (u32 index = module->importedFuncCount(); index < count && index < 24; ++index) {
        const FuncType& signature = *module->funcSignature(index);
        Vector<Value, Pool::Script> arguments;
        Vector<Value, Pool::Script> results;
        arguments.resize(signature.params.size());
        results.resize(signature.results.size());
        constexpr u64 patterns[] = { 0, 7, ~0ull };
        for (const u64 bits : patterns) {
            for (Value& argument : arguments) {
                argument = Value::zero(ValType::V128);
                argument.i64_ = bits;
            }
            Activation call;
            Error failure;
            if (instance->invoke(&call, index, arguments.data(), static_cast<u32>(arguments.size()), results.data(), static_cast<u32>(results.size()), failure))
                fuzz::consume(results.data(), results.size() * sizeof(Value));
        }
    }
    return 0;
}
